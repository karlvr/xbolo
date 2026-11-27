//
//  BaseCollectorBrain+Exploration.swift
//  Standard Autopilot
//
//  Explores the map to find the bases and pillboxes that the player has not seen.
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

    /// Returns the chunk of `pos`. The brain notes chunks where it could not
    /// reach a place to explore.
    func chunkFor(_ pos: TilePos) -> ChunkPos {
        return ChunkPos(cx: pos.x / chunkSize, cy: pos.y / chunkSize)
    }

    func transitionToExploring(tankTile: TilePos) {
        state = .exploring
        exploreTarget = nil
        exploreFailCount = 0
        currentPath = nil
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
                guard !failedExploreChunks.contains(chunkFor(place)) else { continue }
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

    /// Returns true when the tank no longer needs to go to `target`: it shows
    /// few unknown tiles now.
    func exploreTargetIsDone(_ target: TilePos) -> Bool {
        return world.unknownTileCounter().unknown(around: target, radius: viewRadius) < minExploreGain
    }
}
