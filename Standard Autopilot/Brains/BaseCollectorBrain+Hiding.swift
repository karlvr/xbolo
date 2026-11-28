//
//  BaseCollectorBrain+Hiding.swift
//  Standard Autopilot
//
//  Hides in forest from an enemy tank during a retreat to a far base.
//

import Foundation
import BoloKit

/// The deep forest tile where a retreating tank hides from an enemy tank, and
/// the times of the hiding.
struct HidingSpot {
    let tile: TilePos
    /// The step count at which the brain chose the tile.
    let startTick: Int
    /// The step count at which the tank arrived on the tile, or nil.
    var arrivedTick: Int?
    /// The last step count at which an enemy tank was within
    /// `hidingEnemyDistance`.
    var lastEnemyTick: Int
}

extension BaseCollectorBrain {

    /// The distance in tiles to the base from which the tank hides: nearer
    /// bases are quicker to reach than the wait.
    var hidingBaseDistance: Float { 12 }
    /// The distance in tiles within which the tank looks for a hiding tile.
    var hidingSearchRadius: Int { 7 }
    /// The distance in tiles from an enemy tank that a hiding tile needs.
    /// Within 3 tiles of a tank, forest does not hide the other tank.
    var hidingClearance: Float { 5 }
    /// The distance from the tank within which an enemy tank keeps it in its
    /// hiding place.
    var hidingEnemyDistance: Float { 14 }
    /// The steps without an enemy tank near after which the tank leaves its
    /// hiding place: 3 seconds.
    var hidingQuietSteps: Int { 150 }
    /// The steps after which the tank leaves its hiding place whatever the
    /// enemy does: 10 seconds. A tank that hides does not refuel.
    var hidingLimitSteps: Int { 500 }
    /// The steps after the end of a hiding in which the tank does not hide
    /// again: 12 seconds.
    var hidingPauseSteps: Int { 600 }

    /// Hides a retreating tank in deep forest while an enemy tank hunts it and
    /// the base is far, and returns true while the tank hides or drives to its
    /// hiding place. The tank leaves the place when no enemy tank has been
    /// near for `hidingQuietSteps` steps, after `hidingLimitSteps` steps, or
    /// when an enemy tank comes within the range at which the forest does not
    /// hide it.
    func handleHiding(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        let enemyNear = world.enemyTanks.contains { distance($0.position, gameState.tankposition) <= hidingEnemyDistance }
        if var spot = hidingSpot {
            if enemyNear { spot.lastEnemyTick = tickCount }
            let closeEnemy = world.enemyTanks.contains { distance($0.position, gameState.tankposition) < 3.5 }
            let quiet = tickCount - spot.lastEnemyTick >= hidingQuietSteps
            if closeEnemy || quiet || tickCount - spot.startTick >= hidingLimitSteps {
                NSLog("[Brain] Leaving the hiding place at (%d, %d): %@", spot.tile.x, spot.tile.y,
                      closeEnemy ? "an enemy tank is near" : (quiet ? "no enemy tank near" : "the time is over"))
                hidingSpot = nil
                hidingBlockedUntil = tickCount + hidingPauseSteps
                currentPath = nil
                replanCounter = replanInterval
                return false
            }
            if tankTile == spot.tile && gameState.tankspeed < 0.3 {
                spot.arrivedTick = spot.arrivedTick ?? tickCount
                hidingSpot = spot
                cmd.decelerate = true
                return true
            }
            hidingSpot = spot
            if replanCounter >= replanInterval || currentPath == nil {
                if !planPathToTarget(from: tankTile, to: spot.tile, avoidingTanks: true) {
                    hidingSpot = nil
                    hidingBlockedUntil = tickCount + hidingPauseSteps
                    return false
                }
            }
            if let path = currentPath, !path.isEmpty {
                applySteeringToCmd(steering.followPath(path, gameState: gameState), cmd: cmd)
            } else {
                cmd.decelerate = true
            }
            return true
        }
        guard tickCount >= hidingBlockedUntil, fightOrFlight.isHunted, fightOrFlight.advice != .fight,
              let baseTiles = fightOrFlight.baseTiles, baseTiles > hidingBaseDistance,
              gameState.tankhasboat == 0, !world.isDeepForest(at: tankTile) else { return false }
        let enemies = world.enemyTanks.map(\.position)
        guard let tile = world.nearestHidingTile(to: tankTile, within: hidingSearchRadius, clearance: hidingClearance,
                                                 avoiding: enemies) else { return false }
        NSLog("[Brain] Hiding in the forest at (%d, %d) from the enemy tank, the base is %.0f tiles away", tile.x, tile.y, baseTiles)
        hidingSpot = HidingSpot(tile: tile, startTick: tickCount, arrivedTick: nil, lastEnemyTick: tickCount)
        currentPath = nil
        replanCounter = replanInterval
        return true
    }
}
