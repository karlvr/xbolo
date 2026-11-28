//
//  BaseCollectorBrain+Respawn.swift
//  Standard Autopilot
//
//  Counts a death as a refuel when a new tank has the stocks to act, and puts
//  carried pillboxes down where there is no base.
//

import Foundation
import BoloKit

extension BaseCollectorBrain {

    // MARK: - Death as a refuel

    /// The factor and the ticks that a death costs more than the plan estimates,
    /// when the brain compares it with a trip to a base: the tank dies at the
    /// worst place, and the death can cost a base that the tank would take.
    var deathCostWeight: Float { 1.5 }
    var deathCostMargin: Float { 150 }

    /// Returns the tiles of the pillboxes of other players and of the neutral
    /// and friendly bases, for the weights of the starts of the map.
    private func respawnLandmarks() -> (pills: [TilePos], bases: [TilePos]) {
        let pills = world.pills.filter { $0.ownership != .friendly }.map(\.pos)
        let bases = (world.neutralBases + world.friendlyBases).map(\.pos)
        return (pills, bases)
    }

    /// Returns the cost in ticks of a death at `tankTile`: the wait for the
    /// respawn and the drive from the likely start back to the tile.
    func deathCost(at tankTile: TilePos) -> Float {
        let landmarks = respawnLandmarks()
        return respawn.deathCost(returningTo: tankTile, pills: landmarks.pills, bases: landmarks.bases,
                                 ticksPerTile: RefuelPlanner.ticksPerTile)
    }

    /// Returns true when a death refuels the tank for clearly less than a
    /// trip to the nearest friendly base, also a base that a pillbox covers,
    /// because a tank can refuel there too. A tank with no friendly base has
    /// only the death. Otherwise the trip costs the drive to the base, the
    /// time to refuel there and the drive back. The death costs the wait for
    /// the respawn and the drive from the likely start (`RespawnModel`),
    /// times `deathCostWeight`, and `deathCostMargin`.
    func deathBeatsRefuelTrip(from tankTile: TilePos) -> Bool {
        guard let base = world.nearestFriendlyBase(to: tankTile) else { return true }
        let tiles = base.pos.floatDistance(to: tankTile)
        let trip = refuelPlanner().cost(tilesAway: tiles, stocks: stocksOf(base, at: gameTick))
            + tiles * RefuelPlanner.ticksPerTile
        return deathCostWeight * deathCost(at: tankTile) + deathCostMargin < trip
    }

    /// Updates `refuelsByDeath` for the tank on `tankTile`. A death refuels a
    /// tank that carries no pillbox when a new tank has the stocks to
    /// act and the death costs clearly less than a trip to a base. A tank that carries
    /// pillboxes keeps the careful rules: a pillbox that it carries when it
    /// dies has 0 armour and goes to the enemy.
    func updateRefuelsByDeath(tankTile: TilePos) {
        let cheaper = respawn.deathRefuels && deathBeatsRefuelTrip(from: tankTile)
        if cheaper != deathIsCheaper {
            deathIsCheaper = cheaper
            NSLog("[Brain] A death %@ a trip to a base for the tank at (%d, %d) with %d armour and %d shells",
                  cheaper ? "costs less than" : "costs more than", tankTile.x, tankTile.y, stocks.armour, stocks.shells)
        }
        refuelsByDeath = cheaper && stocks.pills == 0
    }

    // MARK: - Pillboxes without a base

    /// The number of friendly pillboxes within 4 tiles of the tank after
    /// which the brain puts no more down where there is no base.
    var fieldPillLimit: Int { 2 }

    /// Returns the tile where the builder puts a carried pillbox down when
    /// the map has no friendly base to put it at, or nil. The tank must be
    /// nearly still, with its builder, the trees for the pillbox and no
    /// hostile pillbox in range. The tile is 1 to 2 tiles from the tank, and the
    /// pillbox must not close the way out from the tank. A pillbox that stands
    /// is ours also when the tank dies, but one that the tank carries when it
    /// dies goes to the enemy.
    func fieldPillSpot(gameState: GSRobotGameState, tankTile: TilePos) -> TilePos? {
        guard world.friendlyBases.isEmpty, gameState.tankpillcount > 0, gameState.tanktrees >= pillTrees,
              gameState.tankhasboat == 0, gameState.tankspeed <= nearEnemyMaxSpeed,
              world.pills.filter({ $0.ownership == .friendly && $0.armorLevel > 0
                                    && $0.pos.floatDistance(to: tankTile) <= 4 }).count < fieldPillLimit else { return nil }
        let tank = gameState.tankposition
        var best: TilePos?
        var bestWalk = Float.greatestFiniteMagnitude
        for dy in -2...2 {
            for dx in -2...2 {
                let spot = TilePos(x: tankTile.x + dx, y: tankTile.y + dy)
                let walk = distance(spot.vec2f, tank)
                guard nearEnemyPillDistance.contains(walk), walk < bestWalk, world.canPlacePill(at: spot),
                      !failedPlacements.contains(spot), world.pillsThreatening(spot).isEmpty,
                      !world.routeCrossesFireLine(from: tank, to: spot.vec2f),
                      world.builderCanWalk(from: tank, to: spot),
                      world.pillKeepsWayOpen(at: spot, around: tankTile) else { continue }
                best = spot
                bestWalk = walk
            }
        }
        return best
    }
}
