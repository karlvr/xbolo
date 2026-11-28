//
//  BaseCollectorBrain+Exploration.swift
//  Standard Autopilot
//
//  Explores the map to find the bases and pillboxes that the player has not
//  seen, and visits parts of the map that the player has not seen for a long
//  time.
//

import Foundation
import BoloKit

extension BaseCollectorBrain {

    // MARK: - Exploration

    /// The fewest unknown tiles that a place to explore must show.
    var minExploreGain: Int { 40 }
    /// The distance that the tank sees, in tiles, in each direction: the game
    /// shows a square of 29 × 29 tiles around the tank.
    var viewRadius: Int { 14 }
    /// The distance between the places that the brain considers.
    var explorePlaceSpacing: Int { 8 }

    /// The ticks after which a part of the map that the tank has not seen is
    /// old enough to visit again: 5 minutes.
    var revisitAgeTicks: Int { 15000 }
    /// The distance from the tank within which a place is not worth a drive
    /// to revisit.
    var revisitMinDistance: Float { 12 }

    /// Returns the chunk of `pos`. The brain notes chunks where it could not
    /// reach a place to explore.
    func chunkFor(_ pos: TilePos) -> ChunkPos {
        return ChunkPos(cx: pos.x / chunkSize, cy: pos.y / chunkSize)
    }

    func transitionToExploring(tankTile: TilePos) {
        state = .exploring
        exploreTarget = nil
        exploreIsRevisit = false
        exploreFailCount = 0
        currentPath = nil
    }

    /// True when the brain has a reason to explore for the targets that the
    /// player has not seen: the game lists bases or pillboxes with no position
    /// yet, and no round of exploration with a boat has found the reachable
    /// map explored.
    var hasUnseenTargetsToFind: Bool {
        return world.unseenTargets > 0 && !reachableMapSeen
    }

    /// Returns true when the tank may go and look at a part of the map that
    /// it has not seen for a long time. This needs opponents, because only
    /// they change the map, and a map that the first round of exploration has
    /// finished. The tank first refuels when it has a base for it.
    func mayRevisit(tankTile: TilePos) -> Bool {
        guard world.hasOpponents, reachableMapSeen || world.unseenTargets == 0 else { return false }
        guard stocks.armour >= Int32(pillAttackMinArmour) || world.nearestSafeFriendlyBase(to: tankTile) == nil else {
            return false
        }
        return pickRevisitTarget(tankTile: tankTile) != nil
    }

    /// Returns the place that the tank saw longest ago, at least
    /// `revisitAgeTicks`, for its distance, or nil when there is none. The
    /// place must be land that the tank can drive to, or water when it has a
    /// boat, and no hostile pillbox may cover it. A place whose chunk the tank
    /// could not reach lately does not count.
    func pickRevisitTarget(tankTile: TilePos) -> TilePos? {
        var best: TilePos?
        var bestScore: Float = 0
        let spacing = ExplorationMemory.placeSpacing
        for y in stride(from: spacing / 2, to: kWorldHeight, by: spacing) {
            for x in stride(from: spacing / 2, to: kWorldWidth, by: spacing) {
                let place = TilePos(x: x, y: y)
                guard let age = explorationMemory.ticksSinceSeen(place, at: tickCount), age >= revisitAgeTicks else { continue }
                let distance = place.floatDistance(to: tankTile)
                guard distance >= revisitMinDistance, !explorationMemory.hasFailed(chunkFor(place), at: tickCount),
                      world.tile(at: place) != .unknownTile, world.pillsThreatening(place).isEmpty else { continue }
                let byWater = world.isWaterTile(at: place) && world.hasBoat
                let onLand = !world.isWaterTile(at: place) && world.movementCost(at: place, inBoat: false) != nil
                guard byWater || onLand else { continue }
                let score = Float(age) / (distance + 20)
                if score > bestScore {
                    best = place
                    bestScore = score
                }
            }
        }
        return best
    }

    /// Returns the place to explore that shows the most unknown tiles for
    /// its distance from the tank, or nil when no place shows enough. The
    /// places are on a grid. A place from which the tank sees no known land
    /// counts less, because it is likely open sea. A place on water counts
    /// only when the tank may take a boat.
    func pickExploreTarget(tankTile: TilePos) -> TilePos? {
        let counter = world.unknownTileCounter()
        var best: TilePos?
        var bestScore: Float = 0
        let half = explorePlaceSpacing / 2
        for y in stride(from: half, to: kWorldHeight, by: explorePlaceSpacing) {
            for x in stride(from: half, to: kWorldWidth, by: explorePlaceSpacing) {
                let place = TilePos(x: x, y: y)
                guard !explorationMemory.hasFailed(chunkFor(place), at: tickCount) else { continue }
                let gain = counter.unknown(around: place, radius: viewRadius)
                guard gain >= minExploreGain else { continue }
                if world.tile(at: place) != .unknownTile {
                    let byWater = world.isWaterTile(at: place) && (exploreByBoat || world.hasBoat)
                    let onLand = !world.isWaterTile(at: place) && world.movementCost(at: place, inBoat: false) != nil
                    guard byWater || onLand else { continue }
                }
                var score = Float(gain) / (place.floatDistance(to: tankTile) + 10)
                if counter.knownLand(around: place, radius: viewRadius + 2) == 0 {
                    score *= 0.3
                }
                if score > bestScore {
                    best = place
                    bestScore = score
                }
            }
        }
        return best
    }

    /// Returns true when the tank no longer needs to go to `target`. A place
    /// that the tank explores for unknown tiles is done when it shows few of
    /// them now. A place that the tank revisits is done when it is in view.
    func exploreTargetIsDone(_ target: TilePos) -> Bool {
        if exploreIsRevisit {
            return (explorationMemory.ticksSinceSeen(target, at: tickCount) ?? Int.max) < replanInterval
        }
        return world.unknownTileCounter().unknown(around: target, radius: viewRadius) < minExploreGain
    }
}
