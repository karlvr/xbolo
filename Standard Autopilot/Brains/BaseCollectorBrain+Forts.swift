//
//  BaseCollectorBrain+Forts.swift
//  Standard Autopilot
//
//  Puts friendly pillboxes together around a group of bases, and makes them
//  fire fast when an enemy tank comes near.
//

import Foundation
import BoloKit

extension BaseCollectorBrain {

    // MARK: - Forts

    /// True when the brain builds forts. A fort defends bases against other
    /// tanks, and the time that it takes costs captures when no other tank
    /// comes.
    var buildsForts: Bool { posture.buildsForts }

    /// The distance within which friendly bases form one group for a fort.
    var fortGroupDistance: Float { 10 }
    /// The friendly pillboxes that the builder puts around each base of the
    /// fort. Each pillbox is 2 to 3 tiles from its base, so the pillboxes of
    /// one base are in range of each other.
    var fortPillsPerBase: Int { 4 }
    /// The extra distance that the tank drives to put its pillboxes down at
    /// the fort, instead of at the nearest safe friendly base.
    var fortDetour: Float { 25 }
    /// The crossings after which a tile counts as busy for a pillbox that
    /// the builder puts down near an enemy tank. A friendly pillbox stops the
    /// tank too.
    var busyTileCrossings: Int { 3 }

    /// Returns the friendly bases within `fortGroupDistance` of `base`,
    /// `base` included.
    func baseGroup(of base: BaseInfo) -> [BaseInfo] {
        return world.friendlyBases.filter { $0.pos.floatDistance(to: base.pos) <= fortGroupDistance }
    }

    /// Returns the friendly base of the fort: the base with the most friendly
    /// bases within `fortGroupDistance`, and of those the nearest to
    /// `tankTile`. Returns nil when there is no safe friendly base.
    func fortBase(near tankTile: TilePos) -> BaseInfo? {
        let safe = world.friendlyBases.filter { world.pillsThreatening($0.pos).isEmpty }
        return safe.max { a, b in
            let groupA = baseGroup(of: a).count, groupB = baseGroup(of: b).count
            if groupA != groupB { return groupA < groupB }
            return a.pos.floatDistance(to: tankTile) > b.pos.floatDistance(to: tankTile)
        }
    }

    /// Returns the number of friendly pillboxes that the builder puts around
    /// `base`: more when `base` is in the group of the fort base `fort`.
    func pillTarget(for base: BaseInfo, fort: BaseInfo?) -> Int {
        guard buildsForts, let fort = fort, base.pos.floatDistance(to: fort.pos) <= fortGroupDistance else { return pillsPerBase }
        return fortPillsPerBase
    }

    /// The shells that the tank needs to shoot a wall to rubble (5), and some
    /// more for shots that miss.
    var pillWallMinShells: Int32 { 8 }
    /// The steps after which the brain gives up shooting a wall for a
    /// pillbox: 8 seconds.
    var pillWallTimeout: Int { 400 }

    /// Returns the kinds of work for a pillbox tile that the tank can do now.
    /// A bridge takes 2 trees on top of the 4 of the pillbox, and the wall
    /// needs shells and a tank that stays on the base while it shoots.
    var possiblePillWork: Set<PillSpot.Preparation> {
        var work: Set<PillSpot.Preparation> = [.ready, .road, .cutForest]
        if stocks.trees >= roadMinTrees { work.insert(.buildBridge) }
        if buildsForts && stocks.shells >= pillWallMinShells { work.insert(.shootWall) }
        return work
    }

    /// The cost of each crossing of the tank over a tile, in tiles of
    /// distance to the nearest friendly pillbox, when the builder chooses a
    /// tile for a pillbox. A pillbox stops the tank, so it goes best where
    /// the tank does not drive. The cost counts at most `busyTileMaxCrossings`
    /// crossings.
    var busyTileCost: Float { 1.0 }
    var busyTileMaxCrossings: Int { 6 }

    /// Returns the tile around `base` where the builder puts a carried
    /// pillbox down, with the work that the tile needs first, or nil when
    /// `base` has its pillboxes or no tile is free. Tiles where a placement
    /// failed and tiles that the builder cannot reach safely from `base` do
    /// not count. Tiles that the tank crosses often count less, because a
    /// pillbox stops the tank.
    func pillSpot(around base: BaseInfo, fort: BaseInfo?) -> PillSpot? {
        return world.pillPlacementSpot(around: base, maxPills: pillTarget(for: base, fort: fort),
                                       excluding: failedPlacements.union(failedRoads),
                                       allowing: possiblePillWork,
                                       isAllowed: { self.builderIsSafe(at: $0, from: base.pos.vec2f) },
                                       cost: { Float(min(self.traffic.count(at: $0), self.busyTileMaxCrossings)) * self.busyTileCost })
    }

    /// True when the tank carries a pillbox and the trees to put it down.
    var canPlacePill: Bool {
        return stocks.pills > 0 && stocks.trees >= pillTrees
    }

    /// Returns true when the tank can put a carried pillbox down around
    /// `base`: it has a pillbox and the trees, and a tile is free.
    func isPlacingPill(on base: BaseInfo, tankTile: TilePos) -> Bool {
        return buildsForts && canPlacePill && pillSpot(around: base, fort: fortBase(near: tankTile)) != nil
    }

    /// Shoots the wall that is the next tile for a pillbox around `base`,
    /// while the tank stands on `base` with the builder in it. When the wall
    /// does not fall within `pillWallTimeout` steps, the brain gives up the
    /// tile. Call this on each step while the tank waits on `base`.
    func shootPillWall(on base: BaseInfo, cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard buildsForts, canPlacePill, tankTile == base.pos, gameState.builderstate == 1,
              let spot = pillSpot(around: base, fort: fortBase(near: tankTile)), spot.preparation == .shootWall else {
            pillWallWork = nil
            return
        }
        if let work = pillWallWork, work.tile == spot.tile {
            if tickCount - work.startTick > pillWallTimeout {
                NSLog("[Brain] The wall at (%d, %d) did not fall — giving up the tile", spot.tile.x, spot.tile.y)
                failedPlacements.insert(spot.tile)
                pillWallWork = nil
                return
            }
        } else {
            NSLog("[Brain] Shooting the wall at (%d, %d) for a pillbox at the base at (%d, %d)", spot.tile.x, spot.tile.y,
                  base.pos.x, base.pos.y)
            pillWallWork = PillWallWork(tile: spot.tile, startTick: tickCount)
        }
        shoot(wall: spot.tile, cmd: cmd, gameState: gameState)
    }

    /// Returns the friendly base where the tank puts its carried pillboxes
    /// down: the base of the fort group with a free tile nearest to the fort
    /// base. A base can have no free tile, for example when walls and roads
    /// surround it. Then the nearest other safe friendly base with a free tile
    /// is the choice. Returns nil when the tank cannot put a pillbox down, or
    /// when that base is more than `fortDetour` farther than the nearest safe
    /// friendly base.
    func pillDeliveryBase(tankTile: TilePos) -> BaseInfo? {
        guard buildsForts, canPlacePill, let fort = fortBase(near: tankTile),
              let nearest = world.nearestSafeFriendlyBase(to: tankTile) else { return nil }
        func isOpen(_ base: BaseInfo) -> Bool {
            return world.pillsThreatening(base.pos).isEmpty && pillSpot(around: base, fort: fort) != nil
        }
        let best = baseGroup(of: fort).filter(isOpen)
            .min(by: { $0.pos.floatDistance(to: fort.pos) < $1.pos.floatDistance(to: fort.pos) })
            ?? world.friendlyBases.filter(isOpen)
                .min(by: { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) })
        guard let base = best,
              base.pos.floatDistance(to: tankTile) <= nearest.pos.floatDistance(to: tankTile) + fortDetour else { return nil }
        return base
    }

    /// The distance from the fort base within which the brain takes live
    /// pillboxes for the fort.
    var fortPillReach: Float { 12 }

    /// Returns a live hostile pillbox near the fort to capture for the fort,
    /// or nil when the fort has its pillboxes or no such pillbox is ready to
    /// attack. No other hostile pillbox may cover it, so that one sortie at a
    /// time takes it.
    func fortPillTarget(tankTile: TilePos, gameState: GSRobotGameState) -> PillInfo? {
        guard buildsForts, let fort = fortBase(near: tankTile), pillSpot(around: fort, fort: fort) != nil else { return nil }
        return pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true) { pill in
            pill.armorLevel > 0 && pill.pos.floatDistance(to: fort.pos) <= self.fortPillReach
                && !self.world.pills.contains { other in
                    other.number != pill.number && other.ownership == .hostile && other.armorLevel > 0
                        && other.pos.floatDistance(to: pill.pos) <= WorldModel.pillRange
                }
        }
    }

    // MARK: - Angry pillboxes

    /// The fire interval in ticks below which a friendly pillbox is fast
    /// enough. A calm pillbox fires each 100 ticks, and each hit halves the
    /// interval, so 3 hits make it fire each 12 ticks.
    var angryInterval: Float { 13 }
    /// The armour that a friendly pillbox must keep. Each hit costs 1 of its
    /// 15 armour, and the builder repairs it later.
    var angryMinArmour: Int { 8 }
    /// The ticks after which the brain gives up making a pillbox angry.
    var angryTimeout: Int { 150 }

    /// Starts to shoot a friendly pillbox when an enemy tank is in its range
    /// and the pillbox fires slowly. A pillbox fires only at the nearest
    /// hostile tank, and each hit on it halves its fire interval, also a hit
    /// by its owner. So a few shells make the pillbox fire fast at the enemy.
    /// It does not start while the tank is on or near the fire line of a
    /// friendly pillbox.
    func considerAngeringPill(gameState: GSRobotGameState) {
        switch state {
        case .angeringPill, .escaping, .buildingBoat:
            return
        case .attackingPill where pillAttack?.underFire ?? false:
            return
        default:
            break
        }
        guard buildsForts, gameState.tankhasboat == 0, gameState.tankshells > Int32(kLowShellsThreshold) + 3 else { return }
        let tank = gameState.tankposition
        // An angry pillbox fires fast at the enemy tank, and its shells hit
        // each tank on the way.
        guard !world.isOnFireLine(tank, margin: WorldModel.fireLineClearance) else { return }
        let candidates = world.pills.filter { pill in
            pill.ownership == .friendly && pill.armorLevel >= angryMinArmour
                && pillHeat.fireInterval(of: pill.number) > angryInterval
                && world.enemyTanks.contains { distance($0.position, pill.pos.vec2f) <= WorldModel.pillRange }
                && distance(tank, pill.pos.vec2f) >= 1.5
                && aiming.canReach(tile: pill.pos, from: tank)
                && world.shellPathIsClear(from: tank, to: pill.pos)
        }
        guard let pill = candidates.min(by: { distance(tank, $0.pos.vec2f) < distance(tank, $1.pos.vec2f) }) else { return }
        NSLog("[Brain] Enemy tank near friendly pillbox %d at (%d, %d) — making it angry", pill.number, pill.pos.x, pill.pos.y)
        angryPill = (pill.number, tickCount)
        currentPath = nil
        state = .angeringPill
    }

    /// Stands and shoots the friendly pillbox until it fires fast, the enemy
    /// tank leaves its range, or the time is over.
    func handleAngeringPill(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let anger = angryPill, let pill = world.pill(number: anger.pill), pill.ownership == .friendly else {
            endAngeringPill()
            return
        }
        let enemyNear = world.enemyTanks.contains { distance($0.position, pill.pos.vec2f) <= WorldModel.pillRange + 1 }
        let onFireLine = world.isOnFireLine(gameState.tankposition)
        if pillHeat.fireInterval(of: pill.number) <= angryInterval || !enemyNear || pill.armorLevel < angryMinArmour
            || tickCount - anger.startTick > angryTimeout || gameState.tankshells <= Int32(kLowShellsThreshold) || onFireLine {
            if onFireLine {
                NSLog("[Brain] The tank is on the fire line of pillbox %d — stop making it angry", pill.number)
            }
            NSLog("[Brain] Pillbox %d fires each %.0f ticks", pill.number, pillHeat.fireInterval(of: pill.number))
            endAngeringPill()
            return
        }
        cmd.decelerate = true
        let dist = distance(gameState.tankposition, pill.pos.vec2f)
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

    // MARK: - Fire lines

    /// The states in which the tank stands and waits.
    private var isWaitingState: Bool {
        switch state {
        case .refueling, .scanning, .angeringPill, .gettingTrees, .buildingBoat:
            return true
        case .navigatingToBase, .attackingBase, .retreatingToRefuel, .exploring, .escaping, .attackingPill,
             .fightingTank, .fetchingBuilder:
            return false
        }
    }

    /// Starts to leave the fire line of a friendly pillbox when the tank
    /// stands on it and waits. The shells of the pillbox hit each tank on the
    /// way to the enemy. A tank that needs to refuel stays on its base: a
    /// retreat chooses a base that is off the fire lines when one is near.
    func considerLeavingFireLine(gameState: GSRobotGameState, tankTile: TilePos) {
        guard isWaitingState, gameState.tankhasboat == 0, gameState.tankspeed < 1.0,
              world.isOnFireLine(gameState.tankposition),
              !(state == .refueling && shouldRetreat(gameState: gameState)),
              let safe = world.nearestSafeTile(from: tankTile) else { return }
        NSLog("[Brain] The tank waits on the fire line of a friendly pillbox — moving to (%d, %d)", safe.x, safe.y)
        escapeTarget = safe
        planPathToTarget(from: tankTile, to: safe)
        state = .escaping
    }

    private func endAngeringPill() {
        angryPill = nil
        replanCounter = replanInterval
        state = .scanning
    }
}
