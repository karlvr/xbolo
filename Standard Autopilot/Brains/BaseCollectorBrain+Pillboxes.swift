//
//  BaseCollectorBrain+Pillboxes.swift
//  Standard Autopilot
//
//  Attacks and captures pillboxes.
//

import Foundation
import BoloKit

/// An attack on one pillbox: the pillbox, the tile to shoot it from, and the
/// phase of the attack.
struct PillAttack {
    enum Phase {
        /// The tank drives to `spot`.
        case approaching
        /// The tank stands in range and fires.
        case firing
        /// The tank stopped firing and stands still until hits push it out
        /// of the pillbox's range. This costs less armour than a turn away
        /// under fire.
        case ceasing(Cease)
    }
    /// The progress of the tank out of range after it stopped firing.
    struct Cease {
        /// The tick and the distance from the pillbox when the tank stopped.
        let startTick: Int32
        let startDistance: Float
        /// The tick of the last hit on the tank, and its armour after it.
        var lastHitTick: Int32
        var armour: Int32

        init(tick: Int32, distance: Float, armour: Int32) {
            startTick = tick
            startDistance = distance
            lastHitTick = tick
            self.armour = armour
        }
    }
    /// The number of the pillbox.
    let pill: Int
    /// The tile that the tank drives to, to shoot the pillbox.
    var spot: TilePos?
    var phase = Phase.approaching
    /// True while the tank stands in the pillbox's fire.
    var underFire: Bool {
        if case .approaching = phase { return false }
        return true
    }
}

extension BaseCollectorBrain {

    // MARK: - Pillbox Attack

    /// The distances from a pillbox of the tiles that the tank drives to, to
    /// shoot it. Near the edge of the pillbox's range of 8 tiles, a few hits
    /// push the tank out of range when the tank stops firing.
    var pillSpotMinDistance: Float { 6.3 }
    var pillSpotMaxDistance: Float { 7.0 }
    /// The distance from a pillbox within which the tank stops and fires,
    /// when its shells reach the pillbox.
    var pillFiringDistance: Float { 7.0 }
    /// The least armour at which the tank stops firing. It stops earlier
    /// when it needs more hits to be pushed out of range, but not earlier
    /// than at `pillCeaseMaxArmour`.
    var pillCeaseArmour: Int { 15 }
    var pillCeaseMaxArmour: Int { 30 }
    /// The distance that one hit pushes the tank, about.
    var pillHitPush: Float { 0.35 }
    /// The distance from a pillbox that its shells reach, with a margin.
    var pillShellReach: Float { 8.6 }
    /// The longest flight of a pillbox shell, in ticks.
    var pillShellFlightTicks: Int32 { 60 }
    /// The ticks after the tank stops firing within which hits must push the
    /// tank back. After that, the tank drives out of range.
    var pillCeaseStuckTicks: Int32 { 30 }
    /// The deepest distance inside a pillbox's range from which the tank
    /// waits for hits to push it out. Each hit pushes the tank about 0.4
    /// tiles.
    var pillCeaseMaxDepth: Float { 1.5 }
    /// The shortest estimated fire interval, in ticks, at which the brain
    /// starts an attack on a live pillbox. A hot pillbox hits the tank many
    /// times before the tank can fire, so the brain waits for it to cool. A
    /// cooler pillbox gives more hits for the armour of one sortie, so with
    /// few bases to refuel on, the brain waits longer.
    var pillAttackMinInterval: Float { 60 }
    /// The shortest interval when the tank can refuel on 2 or more bases.
    var pillAttackMinIntervalManyBases: Float { 30 }
    /// The shortest interval for a sortie that can kill the pillbox.
    var pillFinishMinInterval: Float { 20 }
    /// The fire interval, in ticks, below which a pillbox counts as hot for
    /// the danger of paths.
    var hotPillInterval: Float { 50 }
    /// The armour and shells that the tank needs to start an attack on a live
    /// pillbox. With less, the brain refuels first.
    var pillAttackMinArmour: Int { 35 }
    var pillAttackMinShells: Int { 20 }

    /// Shoots the target pillbox from a firing spot until its armour is 0,
    /// and then drives over it to pick it up. The retreat rule takes the tank
    /// to refuel when its armour is low, and the attack goes on after that.
    func handleAttackingPill(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard var attack = pillAttack, let pill = world.pill(number: attack.pill),
              pill.ownership == .hostile || pill.armorLevel == 0 else {
            // The pillbox is ours and alive, or the map no longer shows it.
            pillAttack = nil
            state = .scanning
            return
        }
        defer { pillAttack = attack }

        if pill.armorLevel == 0 {
            // A dead pillbox: drive over it to pick it up.
            attack.phase = .approaching
            if tankTile.distance(to: pill.pos) <= 1 {
                applySteeringToCmd(steering.steerToward(target: pill.pos.vec2f, gameState: gameState), cmd: cmd)
                return
            }
            if replanCounter >= replanInterval || currentPath == nil {
                if !planPathToTarget(from: tankTile, to: pill.pos, breakWalls: true) {
                    abandonPillAttack(pill)
                    return
                }
            }
            if let path = currentPath, !path.isEmpty {
                followPathBreakingWalls(path, cmd: cmd, gameState: gameState)
            }
            return
        }

        let dist = distance(gameState.tankposition, pill.pos.vec2f)
        let otherPillFires = !world.pillsThreatening(tankTile).allSatisfy({ $0.number == pill.number })
        let inPillRange = dist <= WorldModel.pillRange + 0.2

        if case .ceasing(var cease) = attack.phase {
            // Stand still and let the hits push the tank out of range. The
            // shells in flight reach 8.5 tiles, so wait until the tank is out
            // of their reach too, or until they had time to land. Then the
            // brain refuels, and attacks again when the pillbox is cool.
            if gameState.tankarmor < cease.armour {
                cease.lastHitTick = gameState.tick
            }
            cease.armour = gameState.tankarmor
            attack.phase = .ceasing(cease)
            let quietTicks = gameState.tick - cease.lastHitTick
            let outOfRange = dist > WorldModel.pillRange
            if dist > pillShellReach || (outOfRange && quietTicks >= pillShellFlightTicks) || otherPillFires {
                NSLog("[Brain] Out of range of pillbox %d (armour %d)", pill.number, pill.armorLevel)
                attack.phase = .approaching
                state = .scanning
                return
            }
            // When something behind the tank stops the hits from pushing it,
            // or the hits stop before the tank is out of range, drive out of
            // range.
            let pushed = dist - cease.startDistance
            let stuck = gameState.tick - cease.startTick >= pillCeaseStuckTicks && pushed < 0.25
            if !outOfRange && (stuck || quietTicks >= 2 * pillShellFlightTicks),
               let safe = world.nearestSafeTile(from: tankTile) {
                NSLog("[Brain] Hits do not push the tank from pillbox %d — escaping", pill.number)
                attack.phase = .approaching
                escapeTarget = safe
                planPathToTarget(from: tankTile, to: safe)
                state = .escaping
                return
            }
            cmd.decelerate = true
            return
        }

        // A shell from a boat explodes on land, so the tank fires from land.
        let onLand = gameState.tankhasboat == 0 && !world.isWaterTile(at: tankTile)
        let canFire = onLand && !otherPillFires
            && aiming.canReach(tile: pill.pos, from: gameState.tankposition)
            && world.shellPathIsClear(from: gameState.tankposition, to: pill.pos)
        let firing: Bool
        if case .firing = attack.phase { firing = true } else { firing = false }
        if !firing && gameState.tankarmor <= Int32(pillAttackMinArmour) - 10 {
            // Hits on the way cost too much armour: refuel first.
            NSLog("[Brain] Armour too low to attack pillbox %d", pill.number)
            attack.phase = .approaching
            state = .scanning
            return
        }
        // Brake in time to stop near the edge of the gun's reach: each tile
        // deeper in the pillbox's range costs more hits on the way out.
        let stopping = stoppingDistance(speed: gameState.tankspeed)
        if canFire && (firing || dist - stopping <= pillFiringDistance) {
            // Stand, turn the gun to the pillbox and fire.
            attack.phase = .firing
            cmd.decelerate = true
            let diff = normalizeAngle(angleTo(from: gameState.tankposition, to: pill.pos.vec2f) - gameState.tankangle)
            let turnThreshold = aiming.hitTolerance(distance: dist) / 2
            if diff > turnThreshold {
                cmd.left = true
            } else if diff < -turnThreshold {
                cmd.right = true
            }
            let aim = aiming.aimAtSolid(tile: pill.pos, gameState: gameState)
            cmd.gunup = aim.gunup
            cmd.gundown = aim.gundown
            cmd.fire = aim.fire
            // Stop firing while the armour still covers the hits that push
            // the tank out of the reach of the pillbox's shells.
            // Deeper in the range, the tank drives out (see endPillSortie), so
            // it never keeps more than pillCeaseMaxArmour for the way out.
            let exitHits = Int32(max(0, ((pillShellReach - dist) / pillHitPush).rounded(.up)))
            let ceaseArmour = min(Int32(pillCeaseMaxArmour), max(Int32(pillCeaseArmour), 5 * exitHits + 5))
            if gameState.tankarmor <= ceaseArmour || gameState.tankshells <= Int32(kLowShellsThreshold) {
                endPillSortie(&attack, pill: pill, dist: dist, gameState: gameState, tankTile: tankTile)
            }
            return
        }
        if firing && inPillRange && onLand {
            // Hits pushed the tank out of its gun's reach. Driving back in
            // costs more armour than the hits are worth.
            endPillSortie(&attack, pill: pill, dist: dist, gameState: gameState, tankTile: tankTile)
            cmd.decelerate = true
            return
        }

        // Drive to a firing spot.
        attack.phase = .approaching
        if attack.spot == nil || replanCounter >= replanInterval || currentPath == nil {
            guard let spot = world.firingSpot(at: pill, near: tankTile,
                                              minDistance: pillSpotMinDistance, maxDistance: pillSpotMaxDistance),
                  planPathToTarget(from: tankTile, to: spot, breakWalls: true) else {
                abandonPillAttack(pill)
                return
            }
            attack.spot = spot
        }
        if let path = currentPath, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, gameState: gameState)
        } else {
            cmd.decelerate = true
        }
    }

    /// Ends the fire on `pill`. Near the edge of the pillbox's range, the tank
    /// stands still and a few hits push it out of range. Farther in, the hits
    /// cost too much, so the tank drives out of range.
    func endPillSortie(_ attack: inout PillAttack, pill: PillInfo, dist: Float,
                               gameState: GSRobotGameState, tankTile: TilePos) {
        if WorldModel.pillRange - dist <= pillCeaseMaxDepth {
            attack.phase = .ceasing(PillAttack.Cease(tick: gameState.tick, distance: dist, armour: gameState.tankarmor))
        } else if let safe = world.nearestSafeTile(from: tankTile) {
            NSLog("[Brain] Too deep in the range of pillbox %d — escaping", pill.number)
            attack.phase = .approaching
            escapeTarget = safe
            planPathToTarget(from: tankTile, to: safe)
            state = .escaping
        } else {
            attack.phase = .ceasing(PillAttack.Cease(tick: gameState.tick, distance: dist, armour: gameState.tankarmor))
        }
    }

    /// Gives up the attack on `pill` for a while, because the tank cannot
    /// reach it or a tile to shoot it from.
    func abandonPillAttack(_ pill: PillInfo) {
        NSLog("[Brain] Abandoning pillbox %d at (%d, %d)", pill.number, pill.pos.x, pill.pos.y)
        unreachableTargets[pill.pos] = tickCount
        pillAttack = nil
        currentPath = nil
        state = .scanning
    }

    /// Returns the hostile pillbox to attack, or nil when there is none to
    /// attack now. With `includeLive` false, only dead pillboxes count. A
    /// dead pillbox is the best target, because the tank only
    /// has to drive over it. A live pillbox needs a safe friendly base, where
    /// the tank refuels between attacks, and it must be cool enough. Each
    /// other pillbox that covers a pillbox makes it much harder, so it counts
    /// as 40 more tiles. Only the pillboxes for which `isWanted` returns true
    /// count.
    func pickTargetPill(tankTile: TilePos, gameState: GSRobotGameState, includeLive: Bool,
                        where isWanted: (PillInfo) -> Bool = { _ in true }) -> PillInfo? {
        unreachableTargets = unreachableTargets.filter { tickCount - $0.value < unreachableCooldown }
        let hasRefuelBase = world.nearestSafeFriendlyBase(to: tankTile) != nil
        let readyToFight = gameState.tankarmor >= Int32(pillAttackMinArmour)
            && gameState.tankshells >= Int32(pillAttackMinShells)
        let refuelBases = world.friendlyBases.filter {
            !emptyBases.contains($0.number) && world.pillsThreatening($0.pos).isEmpty
        }.count
        let minInterval = refuelBases >= 2 ? pillAttackMinIntervalManyBases : pillAttackMinInterval
        let candidates = world.pills.filter { pill in
            guard pill.ownership == .hostile, unreachableTargets[pill.pos] == nil, isWanted(pill) else { return false }
            if pill.armorLevel == 0 { return true }
            guard includeLive && hasRefuelBase && readyToFight,
                  !spawnPoints.contains(where: { $0.floatDistance(to: pill.pos) <= spawnSafetyDistance }) else { return false }
            let interval = pillHeat.fireInterval(of: pill.number)
            return interval >= minInterval
                || (interval >= pillFinishMinInterval && pill.armorLevel <= expectedSortieHits(interval: interval))
        }
        func cost(_ pill: PillInfo) -> Float {
            if pill.armorLevel == 0 {
                return pill.pos.floatDistance(to: tankTile)
            }
            let covering = world.pills.filter { other in
                other.number != pill.number && other.ownership == .hostile && other.armorLevel > 0
                    && other.pos.floatDistance(to: pill.pos) <= WorldModel.pillRange
            }.count
            return pill.pos.floatDistance(to: tankTile) + 2.0 * Float(pill.armorLevel) + 40.0 * Float(covering)
        }
        return candidates.min(by: { cost($0) < cost($1) })
    }

    /// The distance within which the brain picks up a dead pillbox before
    /// anything else.
    var deadPillReach: Float { 15 }

    /// Returns the nearest dead pillbox within `deadPillReach` of the tank
    /// that no live hostile pillbox covers, or nil when there is none. A tank
    /// that dies drops its pillboxes with 0 armour, and any tank can pick up a
    /// dead pillbox, the friendly ones too. Pillboxes are hard to capture, so
    /// a dead one near the tank comes first.
    func nearDeadPill(tankTile: TilePos) -> PillInfo? {
        let candidates = world.pills.filter { pill in
            pill.armorLevel == 0 && pill.pos.floatDistance(to: tankTile) <= deadPillReach
                && unreachableTargets[pill.pos] == nil && world.pillsThreatening(pill.pos).isEmpty
        }
        return candidates.min { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
    }

    /// Returns about how many hits a sortie lands on a pillbox whose fire
    /// interval is `interval` ticks at the start: about 8 on a calm pillbox,
    /// and fewer on a hot one, because each hit halves the interval.
    func expectedSortieHits(interval: Float) -> Int {
        return Int(2 * log2(max(interval, PillHeatTracker.hottestInterval) / PillHeatTracker.hottestInterval))
    }

}
