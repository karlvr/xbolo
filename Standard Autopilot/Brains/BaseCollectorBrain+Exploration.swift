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

    /// The tank's visibility radius in tiles (the game uses a 29x29 rect = 14 tiles each side).
    var visibilityRange: Int { 14 }

    /// Mark all chunks that fall within the tank's visibility as explored.
    func markVisibleChunksExplored(tankTile: TilePos) {
        let minCX = max(0, (tankTile.x - visibilityRange) / chunkSize)
        let maxCX = min(kWorldWidth / chunkSize - 1, (tankTile.x + visibilityRange) / chunkSize)
        let minCY = max(0, (tankTile.y - visibilityRange) / chunkSize)
        let maxCY = min(kWorldHeight / chunkSize - 1, (tankTile.y + visibilityRange) / chunkSize)

        for cy in minCY...maxCY {
            for cx in minCX...maxCX {
                exploredChunks.insert(ChunkPos(cx: cx, cy: cy))
            }
        }
    }

    func chunkFor(_ pos: TilePos) -> ChunkPos {
        return ChunkPos(cx: pos.x / chunkSize, cy: pos.y / chunkSize)
    }

    /// Get a passable land tile within the chunk to navigate to: bases and
    /// pillboxes are on land, and the tank sees the sea from the coast.
    /// Tries the center first, then searches nearby within the chunk.
    func passableTileInChunk(_ chunk: ChunkPos) -> TilePos? {
        let baseX = chunk.cx * chunkSize
        let baseY = chunk.cy * chunkSize
        let center = TilePos(x: baseX + chunkSize / 2, y: baseY + chunkSize / 2)
        func isLand(_ pos: TilePos) -> Bool {
            return world.movementCost(at: pos, inBoat: false) != nil && !world.isWaterTile(at: pos)
                && world.tile(at: pos) != .unknownTile
        }

        // Try center first
        if isLand(center) {
            return center
        }

        // Search outward from center within the chunk for a passable tile
        for radius in 1..<(chunkSize / 2) {
            for dx in -radius...radius {
                for dy in -radius...radius {
                    if abs(dx) != radius && abs(dy) != radius { continue }
                    let pos = TilePos(x: center.x + dx, y: center.y + dy)
                    guard pos.x >= baseX, pos.x < baseX + chunkSize,
                          pos.y >= baseY, pos.y < baseY + chunkSize else { continue }
                    if isLand(pos) {
                        return pos
                    }
                }
            }
        }

        // No known land: an unknown tile, which may be land.
        for dy in 0..<chunkSize {
            for dx in 0..<chunkSize {
                let pos = TilePos(x: baseX + dx, y: baseY + dy)
                if world.tile(at: pos) == .unknownTile {
                    return pos
                }
            }
        }
        return nil // Entire chunk is impassable (e.g., ocean)
    }


    func transitionToExploring(tankTile: TilePos) {
        state = .exploring
        exploreTarget = nil
        exploreFailCount = 0
        currentPath = nil
    }

    /// Check whether a chunk is adjacent to (or contains) any known land tiles.
    /// Chunks that are entirely deep sea with no land neighbors are deprioritized
    /// since bolo maps have a central landmass surrounded by ocean.
    func chunkNearLand(_ chunk: ChunkPos) -> Bool {
        // Check this chunk and its 8 neighbors for any non-sea, non-unknown tiles
        for dcy in -1...1 {
            for dcx in -1...1 {
                let cx = chunk.cx + dcx
                let cy = chunk.cy + dcy
                guard cx >= 0, cx < kWorldWidth / chunkSize,
                      cy >= 0, cy < kWorldHeight / chunkSize else { continue }

                let baseX = cx * chunkSize
                let baseY = cy * chunkSize
                // Sample a few positions in the chunk
                for sy in stride(from: 0, to: chunkSize, by: 4) {
                    for sx in stride(from: 0, to: chunkSize, by: 4) {
                        let t = world.tile(at: TilePos(x: baseX + sx, y: baseY + sy))
                        if t != .seaTile && t != .minedSeaTile && t != .unknownTile {
                            return true
                        }
                    }
                }
            }
        }
        return false
    }

    /// Pick the nearest unexplored chunk to navigate toward. Chunks with
    /// known land, or next to it, come first. Open sea comes last.
    func pickExploreTarget(tankTile: TilePos) -> TilePos? {
        let chunksX = kWorldWidth / chunkSize
        let chunksY = kWorldHeight / chunkSize
        let tankChunk = chunkFor(tankTile)

        // The best target and its distance in each tier: land or near land
        // (0), and open sea (2).
        var best: [(target: TilePos, dist: Float)?] = [nil, nil, nil]

        // Search in expanding rings from the tank's chunk
        let maxRadius = max(chunksX, chunksY)
        for radius in 1...maxRadius {
            for dcx in -radius...radius {
                for dcy in -radius...radius {
                    // Only check the border of this ring
                    if abs(dcx) != radius && abs(dcy) != radius { continue }

                    let cx = tankChunk.cx + dcx
                    let cy = tankChunk.cy + dcy
                    guard cx >= 0, cx < chunksX, cy >= 0, cy < chunksY else { continue }

                    let chunk = ChunkPos(cx: cx, cy: cy)
                    if exploredChunks.contains(chunk) { continue }

                    // Find a passable tile in this chunk; skip if entirely impassable
                    guard let target = passableTileInChunk(chunk) else {
                        exploredChunks.insert(chunk) // Mark impassable chunks as explored
                        continue
                    }
                    let dist = target.floatDistance(to: tankTile)
                    let tier = world.tile(at: target) != .unknownTile || chunkNearLand(chunk) ? 0 : 2
                    if dist < best[tier]?.dist ?? .infinity {
                        best[tier] = (target, dist)
                    }
                }
            }
            // The nearest ring with a target of the first tier wins.
            if let land = best[0] { return land.target }
        }
        return best[1]?.target ?? best[2]?.target
    }

}
