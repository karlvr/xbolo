//
//  BaseCollectorBrain+Builder.swift
//  Standard Autopilot
//
//  Uses the builder around friendly bases.
//

import Foundation
import BoloKit

/// The work that the builder went out for, to check when it comes back.
enum BuilderJob {
    /// Put a pillbox down on `spot`, when the tank carried `pillCount`
    /// pillboxes.
    case pill(spot: TilePos, pillCount: Int32)
    /// Build a road on `tile`, which was `before`.
    case road(tile: TilePos, before: GSTileType)
}

extension BaseCollectorBrain {

    // MARK: - Builder

    /// The friendly pillboxes that the builder puts around each base.
    var pillsPerBase: Int { posture.pillsPerBase }
    /// The trees for one pillbox.
    var pillTrees: Int32 { 4 }
    /// The trees for one wall.
    var wallTrees: Int32 { 2 }
    /// The trees that the builder keeps for a pillbox when it builds roads.
    /// A road takes 2.
    var roadMinTrees: Int32 { pillTrees + 2 }
    /// The seconds that a road must save over the crossings of the tank so
    /// far, before the builder builds it.
    var minimumRoadSaving: Float { 4 }
    /// The distance from the tank within which the builder builds roads and
    /// gets trees.
    var builderReach: Float { 8 }
    /// The distance from the tank within which the builder gets trees while
    /// the tank drives. The builder walks back to the tank wherever it is.
    var passingTreeReach: Float { 3 }
    /// The distance from an enemy tank within which the builder does not
    /// work. An enemy tank can shoot the builder.
    var builderEnemyDistance: Float { 10 }
    /// The armour below which the builder repairs a friendly pillbox, and
    /// the distance from the base within which it does.
    var pillRepairBelow: Int { 12 }
    var pillRepairDistance: Float { 6 }
    /// The number of recent places of death that the world model avoids.
    var maxDeathSpots: Int { 8 }
    /// The distance from a spawn point within which the brain does not
    /// attack a live pillbox. A tank that spawns in a boat in the range of a
    /// hot pillbox dies before it can leave the range.
    var spawnSafetyDistance: Float { WorldModel.pillRange + 1 }

    /// Uses the builder. When an enemy tank is near, the builder puts a
    /// carried pillbox down at once (`nearEnemyPillSpot`). While the tank
    /// waits on a friendly base out of the
    /// range of hostile pillboxes, the builder puts carried pillboxes down
    /// around the base, where they defend it, and repairs damaged friendly
    /// pillboxes near it. It gets trees from forest nearby when the tank has
    /// few, from the forest that the tank crosses most first. With trees to
    /// spare, it builds roads on the slow tiles nearby that the tank crosses
    /// most. Away from a base, the builder repairs damaged friendly
    /// pillboxes nearby, and while the tank drives on foot, it gets trees
    /// from forest next to the tank when the tank has few. The builder works
    /// only on tiles that are safe (`builderIsSafe`).
    func useBuilder(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard gameState.builderstate == 1 else { return }
        if let job = builderJob {
            checkBuilderJob(job, gameState: gameState)
            builderJob = nil
        }
        guard cmd.buildercommand == .BUILDERNILL, world.pillsThreatening(tankTile).isEmpty else { return }
        if let spot = nearEnemyPillSpot(gameState: gameState, tankTile: tankTile) {
            let enemyDistance = world.enemyTanks.map { distance($0.position, gameState.tankposition) }.min() ?? 0
            NSLog("[Brain] Builder: pillbox at (%d, %d), enemy tank near at %.1f tiles, %@, %d trees", spot.x, spot.y,
                  enemyDistance, "\(state)", gameState.tanktrees)
            builderJob = .pill(spot: spot, pillCount: gameState.tankpillcount)
            send(.BUILDERPILL, to: spot, cmd: cmd)
        } else if let spot = fieldPillSpot(gameState: gameState, tankTile: tankTile) {
            NSLog("[Brain] Builder: pillbox at (%d, %d), the map has no friendly base, %d trees", spot.x, spot.y,
                  gameState.tanktrees)
            builderJob = .pill(spot: spot, pillCount: gameState.tankpillcount)
            send(.BUILDERPILL, to: spot, cmd: cmd)
        } else if let base = world.base(at: tankTile), base.ownership == .friendly {
            useBuilderOnBase(base, cmd: cmd, gameState: gameState, tankTile: tankTile)
        } else if buildsForts, gameState.tanktrees > 0, state != .angeringPill, let damaged = world.pills.first(where: { pill in
            pill.ownership == .friendly && pill.armorLevel < pillRepairBelow
                && distance(pill.pos.vec2f, gameState.tankposition) <= builderReach
                && builderIsSafe(at: pill.pos) && world.builderCanWalk(from: gameState.tankposition, to: pill.pos)
        }) {
            NSLog("[Brain] Builder: repair pillbox at (%d, %d) on the way", damaged.pos.x, damaged.pos.y)
            send(.BUILDERPILL, to: damaged.pos, cmd: cmd)
        } else if gameState.tanktrees < treeBudget, gameState.tankhasboat == 0, isDrivingState,
                  let forest = world.nearestForest(to: tankTile, within: Int(passingTreeReach.rounded(.up))),
                  distance(forest.vec2f, gameState.tankposition) <= passingTreeReach,
                  !failedRoads.contains(forest), builderIsSafe(at: forest) {
            NSLog("[Brain] Builder: trees at (%d, %d) on the way", forest.x, forest.y)
            builderJob = .road(tile: forest, before: world.tile(at: forest))
            send(.BUILDERTREE, to: forest, cmd: cmd)
        }
    }

    /// True when the tank drives to a goal that does not need the builder,
    /// and no fight or pillbox needs the attention of the tank.
    private var isDrivingState: Bool {
        switch state {
        case .navigatingToBase, .exploring, .retreatingToRefuel, .scanning:
            return true
        case .attackingBase, .refueling, .escaping, .attackingPill, .fightingTank, .buildingBoat, .angeringPill,
             .fetchingBuilder, .gettingTrees:
            return false
        }
    }

    /// Uses the builder while the tank waits on the friendly `base`.
    private func useBuilderOnBase(_ base: BaseInfo, cmd: GSRobotCommandState, gameState: GSRobotGameState,
                                  tankTile: TilePos) {
        let position = gameState.tankposition
        // In quick expansion, the tank keeps one pillbox to block the
        // shells of the next pillbox that it attacks.
        // A blocker helps only while a live hostile pillbox is left to take.
        let keepsBlocker = posture.keepsBlocker
            && world.pills.contains { $0.ownership == .hostile && $0.armorLevel > 0 }
        if gameState.tankpillcount > (keepsBlocker ? 1 : 0) && gameState.tanktrees >= pillTrees,
           let spot = pillSpot(around: base, fort: fortBase(near: tankTile)),
           startPillWork(on: spot, cmd: cmd, gameState: gameState) {
            // The builder is out for the pillbox or for the work before it.
        } else if gameState.tanktrees > 0, let damaged = world.pills.first(where: { pill in
            pill.ownership == .friendly && pill.armorLevel < pillRepairBelow
                && pill.pos.floatDistance(to: base.pos) <= pillRepairDistance
                && builderIsSafe(at: pill.pos) && world.builderCanWalk(from: position, to: pill.pos)
        }) {
            // The builder repairs a damaged pillbox near the base, at about
            // 1 tree for each 4 armour.
            NSLog("[Brain] Builder: repair pillbox at (%d, %d)", damaged.pos.x, damaged.pos.y)
            send(.BUILDERPILL, to: damaged.pos, cmd: cmd)
        } else if gameState.tanktrees < treeBudget,
                  let forest = roadSpot(from: position, forestOnly: true)
                    ?? world.nearestForest(to: tankTile, within: Int(builderReach)),
                  builderIsSafe(at: forest) {
            NSLog("[Brain] Builder: trees at (%d, %d)", forest.x, forest.y)
            builderJob = .road(tile: forest, before: world.tile(at: forest))
            send(.BUILDERTREE, to: forest, cmd: cmd)
        } else if gameState.tanktrees >= roadMinTrees, let tile = roadSpot(from: position, forestOnly: false) {
            NSLog("[Brain] Builder: road at (%d, %d), crossed %d times", tile.x, tile.y, traffic.count(at: tile))
            builderJob = .road(tile: tile, before: world.tile(at: tile))
            send(.BUILDERROAD, to: tile, cmd: cmd)
        }
    }

    /// Sends the builder out for the pillbox on `spot`, or for the work that
    /// comes before it: cutting forest or building a bridge. Returns true
    /// when the builder goes out. Returns false when the tank must do the
    /// work, as with a wall, or lacks the trees for it.
    private func startPillWork(on spot: PillSpot, cmd: GSRobotCommandState, gameState: GSRobotGameState) -> Bool {
        let tile = spot.tile
        switch spot.preparation {
        case .ready, .road:
            NSLog("[Brain] Builder: pillbox at (%d, %d)", tile.x, tile.y)
            builderJob = .pill(spot: tile, pillCount: gameState.tankpillcount)
            send(.BUILDERPILL, to: tile, cmd: cmd)
        case .cutForest:
            NSLog("[Brain] Builder: cutting the forest at (%d, %d) for a pillbox", tile.x, tile.y)
            builderJob = .road(tile: tile, before: world.tile(at: tile))
            send(.BUILDERTREE, to: tile, cmd: cmd)
        case .buildBridge:
            guard gameState.tanktrees >= roadMinTrees else { return false }
            NSLog("[Brain] Builder: bridge at (%d, %d) for a pillbox", tile.x, tile.y)
            builderJob = .road(tile: tile, before: world.tile(at: tile))
            send(.BUILDERROAD, to: tile, cmd: cmd)
        case .shootWall:
            return false
        }
        return true
    }

    /// The steps after which the brain fetches a builder that is out of the
    /// tank. A trip for trees or a road takes a few seconds, and a builder
    /// that the tank left behind often finds its way back.
    var builderStuckTicks: Int { 1500 }
    /// The steps after which the brain gives up fetching the builder.
    var fetchTimeout: Int { 1500 }

    /// Starts to fetch the builder when it has been out of the tank for
    /// `builderStuckTicks` steps and is not next to the tank. The builder
    /// walks back to the tank in a straight line, so a river or a wall can
    /// stop it, and it enters the tank freely only within 0.75 tiles.
    func considerFetchingBuilder(gameState: GSRobotGameState, tankTile: TilePos) {
        guard gameState.builderstate == 2 else {
            builderOutSince = nil
            return
        }
        let since = builderOutSince ?? tickCount
        builderOutSince = since
        // A race for a base comes first.
        switch state {
        case .scanning, .exploring:
            break
        default:
            return
        }
        guard tickCount - since >= builderStuckTicks, !shouldRetreat(gameState: gameState),
              distance(gameState.builderposition, gameState.tankposition) > 1.5,
              world.pillsThreatening(tilePosFromVec2f(gameState.builderposition)).isEmpty else { return }
        let builderTile = tilePosFromVec2f(gameState.builderposition)
        guard planPathToTarget(from: tankTile, to: builderTile) else {
            // Try again later.
            builderOutSince = tickCount
            return
        }
        NSLog("[Brain] Fetching the builder at (%d, %d)", builderTile.x, builderTile.y)
        fetchStartTick = tickCount
        state = .fetchingBuilder
    }

    /// Drives to the builder until it is back in the tank.
    func handleFetchingBuilder(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        let builder = gameState.builderposition
        if gameState.builderstate != 2 || tickCount - fetchStartTick > fetchTimeout {
            if gameState.builderstate == 2 {
                NSLog("[Brain] Cannot fetch the builder")
            }
            builderOutSince = gameState.builderstate == 2 ? tickCount : nil
            currentPath = nil
            state = .scanning
            return
        }
        if distance(builder, gameState.tankposition) <= 0.7 {
            // The builder walks in from here.
            cmd.decelerate = true
            return
        }
        let builderTile = tilePosFromVec2f(builder)
        if tankTile == builderTile || tankTile.distance(to: builderTile) <= 1 {
            applySteeringToCmd(steering.steerToward(target: builder, gameState: gameState, stopAtTarget: true), cmd: cmd)
            return
        }
        if replanCounter >= replanInterval || currentPath == nil {
            if !planPathToTarget(from: tankTile, to: builderTile) {
                builderOutSince = tickCount
                state = .scanning
                return
            }
        }
        if let path = currentPath, !path.isEmpty {
            applySteeringToCmd(steering.followPath(path, gameState: gameState), cmd: cmd)
        }
    }

    /// Sends the builder to `tile` with `command`.
    private func send(_ command: GSBuilderOperation, to tile: TilePos, cmd: GSRobotCommandState) {
        cmd.buildercommand = command
        cmd.builderx = Int32(tile.x)
        cmd.buildery = Int32(tile.y)
    }

    /// Records a job that the builder did not do, so that the builder does
    /// not try it again. Call this when the builder is back in the tank.
    private func checkBuilderJob(_ job: BuilderJob, gameState: GSRobotGameState) {
        switch job {
        case .pill(let spot, let pillCount):
            // When the builder took a pillbox out and still carries it, the
            // placement failed.
            if gameState.tankpillcount >= pillCount {
                NSLog("[Brain] Builder: pillbox at (%d, %d) was not placed", spot.x, spot.y)
                failedPlacements.insert(spot)
            }
        case .road(let tile, let before):
            if world.tile(at: tile) == before {
                NSLog("[Brain] Builder: no change at (%d, %d)", tile.x, tile.y)
                failedRoads.insert(tile)
            }
        }
    }

    /// Returns true when the builder can work on `tile` safely: no hostile
    /// pillbox covers `tile`, no enemy tank is within `builderEnemyDistance`
    /// of it, and the walk from `origin` to `tile` does not come near the
    /// fire line of a friendly pillbox. `origin` is the place where the
    /// builder leaves the tank, and the tank is there by default.
    func builderIsSafe(at tile: TilePos, from origin: Vec2f? = nil) -> Bool {
        return world.pillsThreatening(tile).isEmpty
            && !world.enemyTanks.contains { distance($0.position, tile.vec2f) < builderEnemyDistance }
            && !world.routeCrossesFireLine(from: origin ?? lastTankPosition, to: tile.vec2f)
    }

    /// Returns the tile within `builderReach` of `position` where a road
    /// saves the most time over the crossings of the tank so far, or nil
    /// when no tile saves `minimumRoadSaving` seconds. The builder must reach
    /// the tile safely. With `forestOnly`, only forest counts: there the
    /// builder gets trees.
    func roadSpot(from position: Vec2f, forestOnly: Bool) -> TilePos? {
        var best: TilePos?
        var bestSaving = minimumRoadSaving
        for (tile, count) in traffic.counts {
            guard distance(tile.vec2f, position) <= builderReach,
                  !forestOnly || world.tile(at: tile) == .forestTile,
                  let saving = world.roadSaving(at: tile) else { continue }
            let total = Float(count) * saving
            guard total > bestSaving, !failedRoads.contains(tile), builderIsSafe(at: tile),
                  world.builderCanWalk(from: position, to: tile) else { continue }
            best = tile
            bestSaving = total
        }
        return best
    }


    // MARK: - Pillbox when an enemy tank is near

    /// The distances from the tank between which an enemy tank makes the
    /// brain put a carried pillbox down at once. The enemy tank can shoot
    /// the builder within the range of its gun, so the builder stays in the
    /// tank when the enemy tank is nearer.
    var nearEnemyDistance: ClosedRange<Float> { (kMaxRange + 0.5)...12 }
    /// The distances from the tank, in tiles, between which the builder puts
    /// a pillbox down when an enemy tank is near. A short walk keeps the
    /// builder safe.
    var nearEnemyPillDistance: ClosedRange<Float> { 1.0...2.3 }
    /// The distance from the new pillbox within which the enemy tank must be:
    /// a little less than the range of a pillbox, so that the pillbox fires.
    var nearEnemyPillReach: Float { WorldModel.pillRange - 0.5 }
    /// The speed of the tank, in tiles per second, above which the builder
    /// stays in the tank. The builder walks back to the tank wherever it is,
    /// and a tank that drives away leaves it among the enemy.
    var nearEnemyMaxSpeed: Float { 1.5 }
    /// The number of friendly pillboxes within 4 tiles of the tank after
    /// which the brain puts no more down for an enemy tank.
    var nearEnemyPillLimit: Int { 4 }

    /// Returns the tile where the builder puts a carried pillbox down now
    /// because an enemy tank is near, or nil when it should not. The tank
    /// must carry a pillbox and have the trees for it, with its builder in
    /// it, and it must be nearly still. The enemy tank must be
    /// `nearEnemyDistance` away. A pillbox that stands is ours also when the
    /// tank dies, but one that the tank drops when it dies goes to the
    /// enemy.
    ///
    /// The tile is 1 to 2 tiles from the tank, so the builder walks a short
    /// way. The enemy tank is in the range of a pillbox there, nothing stops
    /// its shells, and the tank is not on its line of fire. Of such tiles,
    /// the tile farthest from the enemy tank is the best.
    func nearEnemyPillSpot(gameState: GSRobotGameState, tankTile: TilePos) -> TilePos? {
        guard gameState.tankpillcount > 0, gameState.tanktrees >= pillTrees, gameState.tankhasboat == 0,
              gameState.tankspeed <= nearEnemyMaxSpeed,
              let enemy = world.enemyTanks.min(by: { distance($0.position, gameState.tankposition)
                                                        < distance($1.position, gameState.tankposition) }),
              nearEnemyDistance.contains(distance(enemy.position, gameState.tankposition)),
              world.pills.filter({ $0.ownership == .friendly && $0.armorLevel > 0
                                    && $0.pos.floatDistance(to: tankTile) <= 4 }).count < nearEnemyPillLimit else { return nil }
        let tank = gameState.tankposition
        let enemyDistance = distance(enemy.position, tank)
        var best: TilePos?
        var bestScore = -Float.greatestFiniteMagnitude
        for dy in -2...2 {
            for dx in -2...2 {
                let spot = TilePos(x: tankTile.x + dx, y: tankTile.y + dy)
                let walk = distance(spot.vec2f, tank)
                guard nearEnemyPillDistance.contains(walk), world.canPlacePill(at: spot), !failedPlacements.contains(spot),
                      distance(enemy.position, spot.vec2f) <= nearEnemyPillReach,
                      world.pillsThreatening(spot).isEmpty,
                      world.pillCanShoot(from: spot, at: enemy.position),
                      FireLine(pill: -1, start: spot.vec2f, end: enemy.position).distance(to: tank)
                        >= WorldModel.fireLineHalfWidth + WorldModel.fireLineClearance,
                      !world.routeCrossesFireLine(from: tank, to: spot.vec2f),
                      world.builderCanWalk(from: tank, to: spot),
                      world.pillKeepsWayOpen(at: spot, around: tankTile) else { continue }
                let busy: Float = traffic.count(at: spot) >= busyTileCrossings ? 1 : 0
                let score = distance(enemy.position, spot.vec2f) - enemyDistance - 0.3 * walk - busy
                if score > bestScore {
                    best = spot
                    bestScore = score
                }
            }
        }
        return best
    }
}
