//
//  BaseCollectorBrain+Builder.swift
//  Standard Autopilot
//
//  Uses the builder around friendly bases.
//

import Foundation
import BoloKit

extension BaseCollectorBrain {

    // MARK: - Builder

    /// The friendly pillboxes that the builder puts around each base.
    var pillsPerBase: Int { 2 }
    /// The trees below which the builder gets more from forest nearby.
    var treeReserve: Int32 { 20 }
    /// The trees for one pillbox.
    var pillTrees: Int32 { 4 }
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

    /// Uses the builder while the tank waits on a friendly base out of the
    /// range of hostile pillboxes. The builder puts carried pillboxes down
    /// around the base, where they defend it, repairs damaged friendly
    /// pillboxes near it, and gets trees from forest nearby when the tank has
    /// few.
    func useBuilder(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard gameState.builderstate == 1 else { return }
        // The builder is back. When it took a pillbox out and still carries
        // it, the placement failed, so do not try that tile again.
        if let placement = lastPlacement {
            if gameState.tankpillcount >= placement.pillCount {
                failedPlacements.insert(placement.spot)
            }
            lastPlacement = nil
        }
        guard cmd.buildercommand == .BUILDERNILL,
              let base = world.base(at: tankTile), base.ownership == .friendly,
              world.pillsThreatening(tankTile).isEmpty else { return }
        if gameState.tankpillcount > 0 && gameState.tanktrees >= pillTrees,
           let spot = world.pillPlacementSpot(around: base, maxPills: pillsPerBase, excluding: failedPlacements) {
            NSLog("[Brain] Builder: pillbox at (%d, %d)", spot.x, spot.y)
            lastPlacement = (spot, gameState.tankpillcount)
            cmd.buildercommand = .BUILDERPILL
            cmd.builderx = Int32(spot.x)
            cmd.buildery = Int32(spot.y)
        } else if gameState.tanktrees > 0, let damaged = world.pills.first(where: { pill in
            pill.ownership == .friendly && pill.armorLevel < pillRepairBelow
                && pill.pos.floatDistance(to: base.pos) <= pillRepairDistance
                && world.builderCanWalk(from: gameState.tankposition, to: pill.pos)
        }) {
            // The builder repairs a damaged pillbox near the base, at about
            // 1 tree for each 4 armour.
            NSLog("[Brain] Builder: repair pillbox at (%d, %d)", damaged.pos.x, damaged.pos.y)
            cmd.buildercommand = .BUILDERPILL
            cmd.builderx = Int32(damaged.pos.x)
            cmd.buildery = Int32(damaged.pos.y)
        } else if gameState.tanktrees < treeReserve, let forest = world.nearestForest(to: tankTile, within: 5) {
            NSLog("[Brain] Builder: trees at (%d, %d)", forest.x, forest.y)
            cmd.buildercommand = .BUILDERTREE
            cmd.builderx = Int32(forest.x)
            cmd.buildery = Int32(forest.y)
        }
    }

}
