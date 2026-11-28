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
        /// The tank waits out of range while the builder builds the walls of
        /// `take`.
        case buildingWalls(startTick: Int)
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
    /// The walls that stop the pillbox's shells, when the attack uses them.
    var take: WallTake?
    /// True after the brain planned walls for this attack, with or without
    /// a plan. A plan costs time, so it is made once.
    var wallsPlanned = false
    /// The tank shells that the cover on the line of fire from `spot` may
    /// take. It is 0 for a spot with a clear line.
    var coverLimit = 0
    /// The steps for which the tank has had no clear line of fire while it
    /// fires, in a row.
    var blockedSteps = 0
    /// The game tick at which the tank, in the fire of the pillbox with no
    /// shells left, started to wait for a death that refuels it, or nil.
    var deathWaitSince: Int32?
    /// True while the tank stands in the pillbox's fire.
    var underFire: Bool {
        switch phase {
        case .approaching, .buildingWalls: return false
        case .firing, .ceasing: return true
        }
    }
}

/// How the tank gets a tile from which it shoots a pillbox.
enum PillAttackWay: Equatable {
    /// A tile with a clear line of fire, out of the range of other pillboxes.
    case plain
    /// A tile with forest or walls on the line of fire. The shells of the tank
    /// and of the pillbox clear the cover, in `shells` shells.
    case throughCover(shells: Int)
    /// A tile that the builder covers with walls against the pillboxes that
    /// fire at it, and against the pillbox itself.
    case behindWalls

    /// The cost in tiles that the way adds to the cost of the attack.
    var extraCost: Float {
        switch self {
        case .plain: return 0
        case .throughCover(let shells): return 4 + 2 * Float(shells)
        case .behindWalls: return 30
        }
    }
}

extension BaseCollectorBrain {

    // MARK: - Pillbox Attack

    /// The distances from a pillbox of the tiles that the tank drives to, to
    /// shoot it. The tank's gun reaches `kMaxRange` tiles, so the spots lie at
    /// the edge of the gun's reach. There, a few hits push the tank out of the
    /// pillbox's range when the tank stops firing.
    var pillSpotMinDistance: Float { kMaxRange - 0.7 }
    var pillSpotMaxDistance: Float { kMaxRange }
    /// The distance from a pillbox within which the tank stops and fires,
    /// when its shells reach the pillbox.
    var pillFiringDistance: Float { kMaxRange }
    /// The game ticks for which a tank without shells waits in the fire of a
    /// pillbox that does not hit it, before it tries another pillbox: 5
    /// seconds.
    var deathWaitTicks: Int32 { 250 }
    /// The least armour at which the tank stops firing. It stops earlier
    /// when it needs more hits to be pushed out of range, but not earlier
    /// than at `pillCeaseMaxArmour`.
    var pillCeaseArmour: Int { 15 }
    var pillCeaseMaxArmour: Int { 30 }
    /// The distance that one hit pushes the tank, about. A hit pushes the tank
    /// 8 pixels and one pixel more for each 5 armour that the tank has lost,
    /// at 16 pixels to a tile: 0.5 to 1.0 tiles. The value is for a tank at
    /// the armour where a sortie ends.
    var pillHitPush: Float { 0.7 }
    /// The steps without a clear line of fire after which a tank that fires
    /// ends the sortie: half a second.
    var pillBlockedStepsLimit: Int { 25 }
    /// The farthest distance beyond the reach of the gun from which a tank
    /// that hits pushed out of reach drives back in, in tiles.
    var pillStepBackDistance: Float { 1.4 }
    /// The armour that the tank keeps for the way home, beyond the hits of the
    /// way out of the reach of a pillbox: one hit. A tank that leaves the reach
    /// of the pillbox with nothing left dies on the first hit of the way to its
    /// base. In 24 games of 60 minutes alone, in a tournament game, the tank
    /// died 96 times without this reserve and 79 times with it, and it held
    /// the same 15 pillboxes at 60 minutes. In 30-minute duels, a reserve of
    /// 5 took about 30% fewer pillboxes, so the reserve is 0.
    var pillHomeReserve: Int32 { 0 }
    /// Returns the armour at which the tank stops firing at a pillbox
    /// `distance` tiles away: the armour that covers the hits that push it out
    /// of the reach of the pillbox's shells and `pillHomeReserve`, at least
    /// `pillCeaseArmour` and at most `pillCeaseMaxArmour` and the reserve.
    func pillCeaseArmourLevel(atDistance distance: Float) -> Int32 {
        let exitHits = Int32(max(0, ((pillShellReach - distance) / pillHitPush).rounded(.up)))
        return min(Int32(pillCeaseMaxArmour) + pillHomeReserve, max(Int32(pillCeaseArmour), 5 * exitHits + 5 + pillHomeReserve))
    }
    /// The ticks that a tank needs, on top of its drive, to stop at the firing
    /// distance after it drove back in.
    var pillSettleTicks: Float { 20 }
    /// Returns about how many hits a tank takes while it stands in the fire of
    /// a pillbox for `ticks` ticks, when the pillbox fires once each `interval`
    /// ticks.
    func pillHits(overTicks ticks: Float, interval: Float) -> Int {
        return Int((ticks / max(interval, PillHeatTracker.hottestInterval)).rounded(.up))
    }
    /// Returns about how many hits a tank takes on its way out of the reach of
    /// a pillbox, from `distance` tiles away, when the pillbox fires once each
    /// `interval` ticks. A tank that stands still is pushed out by the hits.
    /// A tank that drives out from a stop takes the hits of the ticks that it
    /// needs for the drive. The tank takes the way with fewer hits.
    func pillExitHits(atDistance distance: Float, interval: Float) -> Int {
        let depth = max(0, pillShellReach - distance)
        let pushes = Int((depth / pillHitPush).rounded(.up))
        let driveTicks = Float(kTicksPerSec) * (2 * depth / kTankAcceleration).squareRoot()
        return min(pushes, pillHits(overTicks: driveTicks, interval: interval))
    }
    /// Returns the armour that a tank needs to drive back in to the firing
    /// distance of a pillbox, from `distance` tiles away, and to leave its
    /// reach again. The tank takes the hits of the drive back in and of the
    /// way out, which depend on the fire interval of the pillbox, and it keeps
    /// the armour of one more hit and `pillHomeReserve`. A hot pillbox gives a
    /// tank that is out of reach no armour to drive back in.
    func pillReapproachArmour(atDistance distance: Float, interval: Float) -> Int32 {
        let driveTicks = Float(kTicksPerSec) * (2 * max(0, distance - pillFiringDistance) / kTankAcceleration).squareRoot()
        let hitsIn = pillHits(overTicks: driveTicks + pillSettleTicks, interval: interval)
        let hitsOut = pillExitHits(atDistance: pillFiringDistance, interval: interval)
        return Int32(5 * (hitsIn + hitsOut) + 5) + pillHomeReserve
    }
    /// The distance from a pillbox that its shells reach, with a margin.
    var pillShellReach: Float { WorldModel.pillRange + 0.1 }
    /// The longest flight of a pillbox shell, in ticks, with a margin of 3
    /// ticks.
    var pillShellFlightTicks: Int32 {
        Int32(((WorldModel.pillRange - kPillShellStart) / kShellVelocity * Float(kTicksPerSec)).rounded(.up)) + 3
    }
    /// The ticks after the tank stops firing within which hits must push the
    /// tank back. After that, the tank drives out of range.
    var pillCeaseStuckTicks: Int32 { 30 }
    /// The deepest distance inside a pillbox's range from which the tank
    /// waits for hits to push it out. The hits push the tank
    /// `pillHitPush` tiles each, so this is about 3 hits.
    var pillCeaseMaxDepth: Float { 2.5 }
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

    /// True when the tank has the armour and the shells to start an attack on
    /// a live pillbox, or when a death refuels it for less than a trip to a
    /// base (`refuelsByDeath`).
    var readyToAttackPills: Bool {
        return refuelsByDeath
            || (stocks.armour >= Int32(pillAttackMinArmour) && stocks.shells >= Int32(pillAttackMinShells))
    }

    /// True when a live hostile pillbox covers a friendly base and the tank
    /// lacks the armour or the shells to attack it.
    var coveredBaseNeedsStock: Bool {
        return !readyToAttackPills && world.friendlyBases.contains { !world.pillsInRange($0.pos).isEmpty }
    }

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
                    abandonPillAttack(pill, reason: "no path to the dead pillbox")
                    return
                }
            }
            if let path = currentPath, !path.isEmpty {
                followPathBreakingWalls(path, cmd: cmd, gameState: gameState)
            }
            return
        }

        if case .buildingWalls(let startTick) = attack.phase {
            buildWalls(&attack, pill: pill, startTick: startTick, cmd: cmd, gameState: gameState, tankTile: tankTile)
            return
        }

        let dist = distance(gameState.tankposition, pill.pos.vec2f)
        let otherPillFires = !world.pillsThreatening(tankTile).allSatisfy({ $0.number == pill.number })
        let inPillRange = dist <= WorldModel.pillRange + 0.2

        if case .ceasing(var cease) = attack.phase {
            // Stand still and let the hits push the tank out of range. The
            // shells in flight reach `pillShellReach` tiles, so wait until the tank is out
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
        // Behind walls, the tank aims past them at a part of the pillbox
        // tile, not at its centre.
        let window = attack.take == nil ? nil : world.aimWindow(at: pill.pos, from: gameState.tankposition)
        let reaches = window != nil || aiming.canReach(tile: pill.pos, from: gameState.tankposition)
        let lineIsOpen = window != nil
            || (world.coverShells(from: gameState.tankposition, to: pill.pos).map { $0 <= attack.coverLimit } ?? false)
        let canFire = onLand && !otherPillFires && reaches && lineIsOpen
        let firing: Bool
        if case .firing = attack.phase { firing = true } else { firing = false }
        if !firing && gameState.tankarmor <= Int32(pillAttackMinArmour) - 10 && !refuelsByDeath {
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
            attack.blockedSteps = 0
            cmd.decelerate = true
            if let window = window {
                if !firing {
                    NSLog("[Brain] Firing at pillbox %d behind walls: %@, window %.3f", pill.number,
                          world.wallsProtect(from: gameState.tankposition, pill: pill.pos) ? "protected" : "open", window.halfWidth)
                }
                aimThrough(window, cmd: cmd, gameState: gameState)
            } else {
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
            }
            // Stop firing while the armour still covers the hits that push
            // the tank out of the reach of the pillbox's shells.
            // Deeper in the range, the tank drives out (see endPillSortie), so
            // it never keeps more than pillCeaseMaxArmour for the way out.
            let ceaseArmour = pillCeaseArmourLevel(atDistance: dist)
            let outOfShells = gameState.tankshells <= Int32(kLowShellsThreshold)
            if refuelsByDeath {
                // A tank that a death refuels keeps firing: it has no trip to a
                // base to save its armour for. Without shells it stays in the
                // fire of the pillbox until the pillbox kills it. When the
                // pillbox does not hit it, another pillbox must.
                if outOfShells {
                    let since = attack.deathWaitSince ?? gameState.tick
                    attack.deathWaitSince = since
                    if gameState.tick - max(since, lastHitTick) > deathWaitTicks {
                        abandonPillAttack(pill, reason: "no shells, and it does not hit the tank")
                        attack.deathWaitSince = nil
                    }
                }
            } else if gameState.tankarmor <= ceaseArmour || outOfShells {
                endPillSortie(&attack, pill: pill, dist: dist,
                              reason: gameState.tankarmor <= ceaseArmour ? "armour" : "shells",
                              gameState: gameState, tankTile: tankTile)
            }
            return
        }
        if firing && inPillRange && onLand {
            // The tank can lose the clear line for a moment while it brakes
            // and drifts from the firing spot. It drives back to the spot,
            // and does not end the sortie with its armour whole.
            if !otherPillFires && reaches && !lineIsOpen && attack.blockedSteps < pillBlockedStepsLimit,
               let spot = attack.spot {
                attack.blockedSteps += 1
                applySteeringToCmd(steering.steerToward(target: spot.vec2f, gameState: gameState, stopAtTarget: true), cmd: cmd)
                return
            }
            // A hit pushes the tank 0.5 to 1 tile from the pillbox, and a firing
            // spot lies at the edge of the reach of the gun, so one hit can
            // put the tank out of reach with armour to spare. While the tank
            // has that armour, it drives the short way back in and fires on.
            // The armour must also cover the hits of the drive back in, which
            // depend on how fast the pillbox fires.
            let canStepBack = !otherPillFires && lineIsOpen && !reaches && dist <= pillFiringDistance + pillStepBackDistance
            let stepBackArmour = pillReapproachArmour(atDistance: dist, interval: pillHeat.fireInterval(of: pill.number))
            if canStepBack && (refuelsByDeath || gameState.tankarmor > stepBackArmour) {
                applySteeringToCmd(steering.steerToward(target: pill.pos.vec2f, gameState: gameState), cmd: cmd)
                return
            }
            endPillSortie(&attack, pill: pill, dist: dist,
                          reason: otherPillFires ? "another pillbox fires"
                              : (reaches ? "no clear shot"
                                 : (canStepBack ? "pushed out of the reach of the gun, the way back in needs \(stepBackArmour) armour"
                                    : "pushed out of the reach of the gun")),
                          gameState: gameState, tankTile: tankTile)
            cmd.decelerate = true
            return
        }

        // Plan walls when one sortie without them cannot kill the pillbox.
        // Plan walls too when no tile out of the range of other pillboxes is
        // free to fire from: walls can shut those pillboxes out.
        // When the tank has too few trees for the walls, it gets them first.
        let needsWalls = !attack.wallsPlanned && attack.spot == nil && gameState.builderstate != 0
            && (wantsWallTake(pill: pill, gameState: gameState, ignoringTrees: true)
                || attackSpot(for: pill, near: tankTile) == nil)
        if needsWalls, startTreeTripForTake(gameState: gameState, tankTile: tankTile) {
            return
        }
        if needsWalls, gameState.tanktrees >= Int32(2 * wallTakeWalls) {
            attack.wallsPlanned = true
            attack.take = world.wallTake(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                                         maxDistance: pillSpotMaxDistance, wallCount: wallTakeWalls)
        }
        if let take = attack.take, attack.spot == nil {
            NSLog("[Brain] Walls for pillbox %d: %d, and %d against other pillboxes, firing from (%d, %d)",
                  pill.number, take.walls.count, take.coverWalls.count, take.spot.x, take.spot.y)
            attack.spot = take.spot
            attack.phase = .buildingWalls(startTick: tickCount)
            currentPath = nil
            replanCounter = replanInterval
            return
        }

        // Drive to a firing spot.
        attack.phase = .approaching
        if attack.spot == nil || replanCounter >= replanInterval || currentPath == nil {
            let found = attack.take.map { CoveredSpot(tile: $0.spot, coverShells: 0) } ?? attackSpot(for: pill, near: tankTile)
            guard let spot = found?.tile else {
                NSLog("[Brain] Pillbox %d: %@", pill.number,
                      world.spotRingReport(at: pill, minDistance: pillSpotMinDistance, maxDistance: pillSpotMaxDistance).description)
                abandonPillAttack(pill, reason: gameState.tanktrees < 2 ? "no firing spot, and no trees for walls" : "no firing spot")
                return
            }
            guard planPathToTarget(from: tankTile, to: spot, breakWalls: true) else {
                abandonPillAttack(pill, reason: "no path to the firing spot at (\(spot.x), \(spot.y))")
                return
            }
            if attack.spot == nil, let found = found {
                NSLog("[Brain] Spot for pillbox %d at (%d, %d): %@", pill.number, spot.x, spot.y,
                      attack.take != nil ? "behind walls" : (found.coverShells == 0 ? "plain" : "through cover of \(found.coverShells) shells"))
            }
            attack.spot = spot
            // One more shell than the plan gives, for the difference between
            // the tile centre and the place where the tank stands.
            attack.coverLimit = (found?.coverShells ?? 0) > 0 ? found!.coverShells + 1 : 0
        }
        if let path = currentPath, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, gameState: gameState)
        } else {
            cmd.decelerate = true
        }
    }

    /// The steps without an enemy tank within sight after which the brain
    /// starts the pillbox work that takes a long time away from the bases:
    /// 2 minutes. A tank that comes back from such a sortie with 10 to 20
    /// armour is easy prey for an enemy tank, and in duels the sorties lost
    /// bases when an enemy tank was near.
    var pillWorkQuietSteps: Int { 6000 }

    /// True when no enemy tank came within sight for the last
    /// `pillWorkQuietSteps` steps, or when the game has no opponents.
    var enemiesAreFar: Bool {
        guard let since = threatWatch.stepsSinceEnemy(at: tickCount) else { return true }
        return since >= pillWorkQuietSteps
    }

    /// The steps for which the brain keeps the way to attack a pillbox.
    var attackWayCacheSteps: Int { 150 }

    /// Returns the cheapest way to get a firing spot for `pill`, or nil when
    /// there is none: a plain spot, a spot behind cover that the shells clear,
    /// or a spot behind walls that the builder builds. The brain keeps the
    /// answer for `attackWayCacheSteps` steps.
    func attackWay(for pill: PillInfo, near tankTile: TilePos, gameState: GSRobotGameState) -> PillAttackWay? {
        if let cached = attackWays[pill.number], tickCount - cached.tick < attackWayCacheSteps {
            return cached.way
        }
        let way: PillAttackWay?
        if let spot = attackSpot(for: pill, near: tankTile) {
            way = spot.coverShells == 0 ? .plain : .throughCover(shells: spot.coverShells)
        } else if enemiesAreFar, gameState.builderstate != 0,
                  world.wallTake(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                                 maxDistance: pillSpotMaxDistance, wallCount: wallTakeWalls) != nil {
            way = .behindWalls
        } else {
            way = nil
        }
        attackWays[pill.number] = (tickCount, way)
        return way
    }

    /// Returns the live hostile pillbox to attack first for the safety of the
    /// friendly bases, or nil when none covers a friendly base or the tank is
    /// not ready to fight it. A pillbox of any owner, neutral included, covers
    /// a base when it is within its range. A pillbox that covers a base fires
    /// at the tank each time that it refuels there, and at each tank of the
    /// player that drives to the base. When no way gets a firing spot for it,
    /// the pillboxes that cover its firing tiles come first.
    func guardPillTarget(tankTile: TilePos, gameState: GSRobotGameState) -> PillInfo? {
        var guards: [PillInfo] = []
        for base in world.friendlyBases {
            for pill in world.pillsInRange(base.pos) where !guards.contains(where: { $0.number == pill.number }) {
                guards.append(pill)
            }
        }
        guard !guards.isEmpty else { return nil }
        guard enemiesAreFar else { return nil }
        var wanted = Set(guards.map(\.number))
        for pill in guards {
            if attackWay(for: pill, near: tankTile, gameState: gameState) == nil {
                for other in world.pillsCoveringRing(of: pill, minDistance: pillSpotMinDistance,
                                                     maxDistance: pillSpotMaxDistance) {
                    wanted.insert(other.number)
                }
            }
        }
        return pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true, relaxed: true) {
            wanted.contains($0.number)
        }
    }

    /// The most tank shells of cover on the line of fire that the brain
    /// accepts at a firing spot.
    var pillCoverShellsLimit: Int { 6 }

    /// Returns the tile from which the tank shoots `pill`: a plain firing
    /// spot, or when there is none, a tile where the forest and the walls on
    /// the line of fire take at most `pillCoverShellsLimit` shells. The shells
    /// of the tank and of the pillbox clear that cover.
    func attackSpot(for pill: PillInfo, near tankTile: TilePos) -> CoveredSpot? {
        if let plain = world.firingSpot(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                                        maxDistance: pillSpotMaxDistance) {
            return CoveredSpot(tile: plain, coverShells: 0)
        }
        guard enemiesAreFar else { return nil }
        return world.coveredFiringSpot(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                                       maxDistance: pillSpotMaxDistance, maxCoverShells: pillCoverShellsLimit)
    }

    /// Ends the fire on `pill`. Near the edge of the pillbox's range, the tank
    /// stands still and a few hits push it out of range. Farther in, the hits
    /// cost too much, so the tank drives out of range.
    func endPillSortie(_ attack: inout PillAttack, pill: PillInfo, dist: Float, reason: String,
                       gameState: GSRobotGameState, tankTile: TilePos) {
        NSLog("[Brain] Sortie on pillbox %d ends (%@): the tank has %d armour and %d shells, the pillbox %d armour at %.1f tiles",
              pill.number, reason, gameState.tankarmor, gameState.tankshells, pill.armorLevel, dist)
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

    // MARK: - Walls

    /// The walls that the builder builds for one attack. Each wall stops 5
    /// shells and costs 2 trees. One wall next to the pillbox is the most
    /// robust, and a second wall costs another trip of the builder: in 24
    /// games of 30 minutes alone, two walls captured 157 pillboxes and one
    /// wall 174.
    var wallTakeWalls: Int { 1 }
    /// The steps after which the brain gives up building walls.
    var wallBuildTimeout: Int { 1500 }

    /// Returns true when the attack on `pill` should use walls: one sortie
    /// without them cannot kill it, and the tank has a builder and the trees
    /// for a wall.
    func wantsWallTake(pill: PillInfo, gameState: GSRobotGameState, ignoringTrees: Bool = false) -> Bool {
        return gameState.builderstate != 0 && (ignoringTrees || gameState.tanktrees >= Int32(2 * wallTakeWalls))
            && pill.armorLevel > expectedSortieHits(interval: pillHeat.fireInterval(of: pill.number))
    }

    /// Waits out of the range of `pill` while the builder builds the walls of
    /// the attack, one at a time. When they stand, or when the builder cannot
    /// build more, the tank drives to its firing spot.
    func buildWalls(_ attack: inout PillAttack, pill: PillInfo, startTick: Int, cmd: GSRobotCommandState,
                    gameState: GSRobotGameState, tankTile: TilePos) {
        guard let take = attack.take else {
            attack.phase = .approaching
            return
        }
        let missing = take.allWalls.filter { !world.isShellBlock(at: $0) }
        let built = take.allWalls.count - missing.count
        let outOfTrees = gameState.tanktrees < 2 && gameState.builderstate == 1
        if missing.isEmpty || tickCount - startTick > wallBuildTimeout || outOfTrees {
            NSLog("[Brain] %d of %d walls for pillbox %d", built, take.allWalls.count, pill.number)
            // Without its cover walls, the firing spot is in the range of
            // other pillboxes.
            if take.coverWalls.contains(where: { !world.isWall(at: $0) }) {
                abandonPillAttack(pill)
                return
            }
            if built == 0 {
                attack.take = nil
                attack.spot = nil
            }
            attack.phase = .approaching
            currentPath = nil
            replanCounter = replanInterval
            return
        }
        // Wait out of range, on the line from the pillbox through the firing
        // spot.
        let staging = take.staging
        if tankTile.distance(to: staging) > 1 || distance(gameState.tankposition, pill.pos.vec2f) < WorldModel.pillRange + 0.5 {
            if replanCounter >= replanInterval || currentPath == nil {
                if !planPathToTarget(from: tankTile, to: staging, breakWalls: false) {
                    attack.take = nil
                    attack.spot = nil
                    attack.phase = .approaching
                    return
                }
            }
            if let path = currentPath, !path.isEmpty {
                applySteeringToCmd(steering.followPath(path, gameState: gameState), cmd: cmd)
            }
            return
        }
        cmd.decelerate = true
        // A pillbox fires only at tanks, and the tank waits out of its range,
        // so only an enemy tank endangers the builder.
        guard gameState.builderstate == 1, cmd.buildercommand == .BUILDERNILL, let wall = missing.first,
              !world.enemyTanks.contains(where: { distance($0.position, wall.vec2f) < builderEnemyDistance }) else { return }
        guard world.builderCanWalk(from: gameState.tankposition, to: wall) else {
            NSLog("[Brain] The builder cannot reach the wall at (%d, %d)", wall.x, wall.y)
            if take.coverWalls.contains(where: { !world.isWall(at: $0) }) {
                abandonPillAttack(pill)
                return
            }
            attack.take = built == 0 ? nil : WallTake(spot: take.spot, coverWalls: take.coverWalls,
                                                      walls: take.walls.filter { world.isShellBlock(at: $0) },
                                                      staging: staging)
            if built == 0 { attack.spot = nil }
            attack.phase = .approaching
            return
        }
        // A carried pillbox stops 15 shells, a wall 5. Cover walls are walls:
        // the line-of-fire check counts only walls.
        if !take.coverWalls.contains(wall), gameState.tankpillcount > 0, gameState.tanktrees >= pillTrees,
           world.canPlacePill(at: wall) {
            NSLog("[Brain] Builder: blocker pillbox at (%d, %d) for pillbox %d", wall.x, wall.y, pill.number)
            cmd.buildercommand = .BUILDERPILL
        } else {
            NSLog("[Brain] Builder: wall at (%d, %d) for pillbox %d", wall.x, wall.y, pill.number)
            cmd.buildercommand = .BUILDERWALL
        }
        cmd.builderx = Int32(wall.x)
        cmd.buildery = Int32(wall.y)
    }

    /// Turns the tank into the middle of `window`, sets the gun range to
    /// reach the pillbox tile, and fires when the tank points inside the
    /// window.
    func aimThrough(_ window: AimWindow, cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        let diff = normalizeAngle(window.centre - gameState.tankangle)
        let threshold = max(window.halfWidth / 3, 0.004)
        if diff > threshold {
            cmd.left = true
        } else if diff < -threshold {
            cmd.right = true
        }
        let wantedRange = min(window.entryDistance + 1.0, kMaxRange)
        if gameState.gunrange < wantedRange - 0.25 {
            cmd.gunup = true
        } else if gameState.gunrange > wantedRange + 0.75 {
            cmd.gundown = true
        }
        cmd.fire = abs(diff) < window.halfWidth - 0.003 && gameState.gunrange >= window.entryDistance + 0.15
    }

    /// The steps for which the brain does not attack a pillbox again after
    /// it found no way to attack it: a minute.
    var pillRetrySteps: Int { 3000 }

    /// Gives up the attack on `pill` for a while, because the tank cannot
    /// reach it or a tile to shoot it from.
    func abandonPillAttack(_ pill: PillInfo, reason: String = "no way to attack it") {
        NSLog("[Brain] Abandoning pillbox %d at (%d, %d): %@", pill.number, pill.pos.x, pill.pos.y, reason)
        unreachableTargets[pill.pos] = tickCount
        pillRetryAfter[pill.pos] = tickCount + pillRetrySteps
        pillAttack = nil
        currentPath = nil
        state = .scanning
    }

    /// Returns the hostile pillbox to attack, or nil when there is none to
    /// attack now. With `includeLive` false, only dead pillboxes count. A
    /// dead pillbox is the best target, because the tank only
    /// has to drive over it. A live pillbox needs a safe friendly base, where
    /// the tank refuels between attacks, unless a death refuels the tank
    /// (`refuelsByDeath`), and it must be cool enough. Each
    /// other pillbox that covers a pillbox makes it much harder, so it counts
    /// as 40 more tiles. A pillbox that the tank can shoot only through cover
    /// or from behind walls costs more, and a pillbox with no way to shoot it
    /// (`attackWay`) does not count. Only the pillboxes for which `isWanted`
    /// returns true count. With `relaxed` true, a pillbox needs no safe
    /// friendly base: the tank takes pillboxes that endanger its own bases,
    /// and those bases are not safe until it does.
    func pickTargetPill(tankTile: TilePos, gameState: GSRobotGameState, includeLive: Bool, relaxed: Bool = false,
                        where isWanted: (PillInfo) -> Bool = { _ in true }) -> PillInfo? {
        unreachableTargets = unreachableTargets.filter { tickCount - $0.value < unreachableCooldown }
        let hasRefuelBase = world.nearestSafeFriendlyBase(to: tankTile) != nil
        let readyToFight = readyToAttackPills
        let refuelBases = world.friendlyBases.filter {
            !emptyBases.contains($0.number) && world.pillsThreatening($0.pos).isEmpty
        }.count
        let minInterval = refuelBases >= 2 ? pillAttackMinIntervalManyBases : pillAttackMinInterval
        let candidates = world.pills.filter { pill in
            guard pill.ownership == .hostile, unreachableTargets[pill.pos] == nil,
                  (pillRetryAfter[pill.pos] ?? 0) <= tickCount, isWanted(pill) else { return false }
            if pill.armorLevel == 0 { return true }
            let interval = pillHeat.fireInterval(of: pill.number)
            // A tank that spawns in a boat in the range of a hot pillbox dies.
            let spawnsNear = interval < PillHeatTracker.calmInterval
                && spawnPoints.contains(where: { $0.floatDistance(to: pill.pos) <= spawnSafetyDistance })
            guard includeLive && (hasRefuelBase || relaxed || refuelsByDeath) && readyToFight, !spawnsNear else { return false }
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
        // The cheapest pillbox that the tank has a way to shoot. A way costs
        // more than a plain spot, and the search for it is slow, so the brain
        // looks for it on the pillboxes in order of their cost, and stops when
        // the next pillbox costs more than the best total so far.
        var best: (pill: PillInfo, total: Float)?
        for pill in candidates.sorted(by: { cost($0) < cost($1) }) {
            let base = cost(pill)
            if let best = best, base >= best.total { break }
            var total = base
            if pill.armorLevel > 0 {
                guard let way = attackWay(for: pill, near: tankTile, gameState: gameState) else { continue }
                total += way.extraCost
            }
            if best == nil || total < best!.total {
                best = (pill, total)
            }
        }
        return best?.pill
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
