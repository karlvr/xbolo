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
    var pillsPerBase: Int { 2 }
    /// The trees below which the builder gets more from forest nearby.
    var treeReserve: Int32 { 20 }
    /// The trees for one pillbox.
    var pillTrees: Int32 { 4 }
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
    var spawnSafetyDistance: Float { 9.0 }

    /// Uses the builder. While the tank waits on a friendly base out of the
    /// range of hostile pillboxes, the builder puts carried pillboxes down
    /// around the base, where they defend it, and repairs damaged friendly
    /// pillboxes near it. It gets trees from forest nearby when the tank has
    /// few, from the forest that the tank crosses most first. With trees to
    /// spare, it builds roads on the slow tiles nearby that the tank crosses
    /// most. While the tank drives on foot, the builder gets trees from
    /// forest next to the tank when the tank has few.
    func useBuilder(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard gameState.builderstate == 1 else { return }
        if let job = builderJob {
            checkBuilderJob(job, gameState: gameState)
            builderJob = nil
        }
        guard cmd.buildercommand == .BUILDERNILL, world.pillsThreatening(tankTile).isEmpty else { return }
        if let base = world.base(at: tankTile), base.ownership == .friendly {
            useBuilderOnBase(base, cmd: cmd, gameState: gameState, tankTile: tankTile)
        } else if gameState.tanktrees < treeReserve, gameState.tankhasboat == 0, isDrivingState,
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
        case .attackingBase, .refueling, .escaping, .attackingPill, .fightingTank, .buildingBoat:
            return false
        }
    }

    /// Uses the builder while the tank waits on the friendly `base`.
    private func useBuilderOnBase(_ base: BaseInfo, cmd: GSRobotCommandState, gameState: GSRobotGameState,
                                  tankTile: TilePos) {
        let position = gameState.tankposition
        if gameState.tankpillcount > 0 && gameState.tanktrees >= pillTrees,
           let spot = world.pillPlacementSpot(around: base, maxPills: pillsPerBase,
                                              excluding: failedPlacements.union(traffic.counts.keys)) {
            NSLog("[Brain] Builder: pillbox at (%d, %d)", spot.x, spot.y)
            builderJob = .pill(spot: spot, pillCount: gameState.tankpillcount)
            send(.BUILDERPILL, to: spot, cmd: cmd)
        } else if gameState.tanktrees > 0, let damaged = world.pills.first(where: { pill in
            pill.ownership == .friendly && pill.armorLevel < pillRepairBelow
                && pill.pos.floatDistance(to: base.pos) <= pillRepairDistance
                && world.builderCanWalk(from: position, to: pill.pos)
        }) {
            // The builder repairs a damaged pillbox near the base, at about
            // 1 tree for each 4 armour.
            NSLog("[Brain] Builder: repair pillbox at (%d, %d)", damaged.pos.x, damaged.pos.y)
            send(.BUILDERPILL, to: damaged.pos, cmd: cmd)
        } else if gameState.tanktrees < treeReserve,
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
                failedPlacements.insert(spot)
            }
        case .road(let tile, let before):
            if world.tile(at: tile) == before {
                NSLog("[Brain] Builder: no change at (%d, %d)", tile.x, tile.y)
                failedRoads.insert(tile)
            }
        }
    }

    /// Returns true when no hostile pillbox covers `tile` and no enemy tank
    /// is within `builderEnemyDistance` of it.
    func builderIsSafe(at tile: TilePos) -> Bool {
        return world.pillsThreatening(tile).isEmpty
            && !world.enemyTanks.contains { distance($0.position, tile.vec2f) < builderEnemyDistance }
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

}
