//
//  FiringSpots.swift
//  Standard Autopilot
//
//  Finds the tiles from which the tank can shoot a pillbox when no plain
//  firing spot exists, and gives the reason why a tile is not a plain
//  firing spot.
//

import Foundation
import BoloKit

/// A tile from which the tank shoots a pillbox through cover, and the shells
/// that the cover takes before the line of fire is clear.
struct CoveredSpot: Equatable {
    let tile: TilePos
    /// The tank shells that clear the cover on the line from `tile` to the
    /// pillbox: 1 for each forest tile and 5 for each wall.
    let coverShells: Int
}

/// The count of tiles of the shooting ring of a pillbox by the first reason
/// why each tile is not a plain firing spot.
struct SpotRingReport: CustomStringConvertible {
    var tiles = 0
    /// The tile is water, or the tank cannot drive on it.
    var water = 0
    /// The tile is forest: a shell that starts in forest stops at once.
    var forest = 0
    /// Water or a wall lies in the 2 tiles behind the tile.
    var noRoom = 0
    /// Another live hostile pillbox fires at the tile.
    var covered = 0
    /// Forest or a wall on the line of fire to the pillbox, and nothing else.
    var cover = 0
    /// Something that tank shells do not clear stands on the line of fire.
    var blocked = 0
    /// The tile is a plain firing spot.
    var plain = 0

    var description: String {
        return "ring \(tiles): water \(water), forest \(forest), no room \(noRoom), covered \(covered), cover \(cover), blocked \(blocked), plain \(plain)"
    }
}

extension WorldModel {

    /// The tank shells that clear a forest tile or a wall on a line of fire.
    /// A forest tile becomes grass with 1 shell. A wall takes 5 shells, and a
    /// damaged wall takes between 1 and 4, so the count for it is 3.
    static let forestCoverShells = 1
    static let wallCoverShells = 5
    static let damagedWallCoverShells = 3

    /// Returns the tiles at `minDistance` to `maxDistance` tiles from `pill`.
    func shootingRing(at pill: PillInfo, minDistance: Float, maxDistance: Float) -> [TilePos] {
        let reach = Int(maxDistance.rounded(.up))
        var ring: [TilePos] = []
        for dy in -reach...reach {
            for dx in -reach...reach {
                let spot = TilePos(x: pill.pos.x + dx, y: pill.pos.y + dy)
                let d = spot.floatDistance(to: pill.pos)
                if d >= minDistance && d <= maxDistance {
                    ring.append(spot)
                }
            }
        }
        return ring
    }

    /// Returns the tank shells that a shell from `from` toward the tile
    /// `target` needs to clear the forest and the walls on its way, or nil
    /// when something else stops the shell: a boat, a pillbox or a hostile
    /// base. A clear line gives 0. This follows `shellPathIsClear`.
    func coverShells(from: Vec2f, to target: TilePos) -> Int? {
        let end = target.vec2f
        let length = distance(from, end)
        let steps = Int(length / 0.1)
        var last = TilePos(x: -1, y: -1)
        var shells = 0
        for i in 0..<max(steps, 1) {
            let t = Float(i) / Float(max(steps, 1))
            let pos = tilePosFromVec2f(Vec2f(x: from.x + (end.x - from.x) * t, y: from.y + (end.y - from.y) * t))
            if pos == target { return shells }
            if pos == last { continue }
            last = pos
            let tile = self.tile(at: pos)
            guard stopsLandShell(tile) else { continue }
            switch tile {
            case .forestTile, .minedForestTile: shells += Self.forestCoverShells
            case .wallTile: shells += Self.wallCoverShells
            case .damagedWallTile: shells += Self.damagedWallCoverShells
            default: return nil
            }
        }
        return shells
    }

    /// Returns the land tile from which a tank coming from `near` can shoot
    /// `pill` through cover of at most `maxCoverShells` shells, or nil when
    /// there is none. The tile has the properties of a plain firing spot
    /// (`firingSpot(at:near:minDistance:maxDistance:)`), but forest or a wall
    /// may stand on its line of fire. Of the tiles it takes the one with the
    /// highest score: the least cover, and then the nearest to the point at
    /// `maxDistance` on the side of the pillbox that faces `near`.
    ///
    /// The pillbox fires at a tank on the tile, and its shells clear the cover
    /// on the line too, so the cover falls from both sides.
    func coveredFiringSpot(at pill: PillInfo, near: TilePos, minDistance: Float, maxDistance: Float,
                           maxCoverShells: Int) -> CoveredSpot? {
        let toNear = near.floatDistance(to: pill.pos)
        guard toNear > 0 else { return nil }
        let ideal = Vec2f(x: pill.pos.vec2f.x + Float(near.x - pill.pos.x) / toNear * maxDistance,
                          y: pill.pos.vec2f.y + Float(near.y - pill.pos.y) / toNear * maxDistance)
        var best: CoveredSpot?
        var bestScore = Float.greatestFiniteMagnitude
        for spot in shootingRing(at: pill, minDistance: minDistance, maxDistance: maxDistance) {
            let score = distance(spot.vec2f, ideal)
            guard score < bestScore else { continue }
            guard tile(at: spot) != .unknownTile, !isWaterTile(at: spot), !isForestTile(at: spot),
                  movementCost(at: spot) != nil, hasRoomBehind(spot, awayFrom: pill.pos),
                  pillsThreatening(spot).allSatisfy({ $0.number == pill.number }),
                  let shells = coverShells(from: spot.vec2f, to: pill.pos), shells <= maxCoverShells else { continue }
            // Each shell of cover counts as 2 tiles of walk.
            let total = score + 2.0 * Float(shells)
            if total < bestScore {
                best = CoveredSpot(tile: spot, coverShells: shells)
                bestScore = total
            }
        }
        return best
    }

    /// Returns the live hostile pillboxes, other than `pill`, that fire at a
    /// tile of its shooting ring that would be a firing spot but for them.
    /// The tank has no spot until it takes one of them.
    func pillsCoveringRing(of pill: PillInfo, minDistance: Float, maxDistance: Float) -> [PillInfo] {
        var result: [PillInfo] = []
        for spot in shootingRing(at: pill, minDistance: minDistance, maxDistance: maxDistance) {
            guard tile(at: spot) != .unknownTile, !isWaterTile(at: spot), !isForestTile(at: spot),
                  movementCost(at: spot) != nil, hasRoomBehind(spot, awayFrom: pill.pos), coverShells(from: spot.vec2f, to: pill.pos) != nil else { continue }
            for other in pillsThreatening(spot) where other.number != pill.number
                && !result.contains(where: { $0.number == other.number }) {
                result.append(other)
            }
        }
        return result
    }

    /// Returns the count of the tiles of the shooting ring of `pill` by the
    /// first reason why each is not a plain firing spot.
    func spotRingReport(at pill: PillInfo, minDistance: Float, maxDistance: Float) -> SpotRingReport {
        var report = SpotRingReport()
        for spot in shootingRing(at: pill, minDistance: minDistance, maxDistance: maxDistance) {
            report.tiles += 1
            if tile(at: spot) == .unknownTile || isWaterTile(at: spot) || movementCost(at: spot) == nil {
                report.water += 1
            } else if isForestTile(at: spot) {
                report.forest += 1
            } else if !hasRoomBehind(spot, awayFrom: pill.pos) {
                report.noRoom += 1
            } else if !pillsThreatening(spot).allSatisfy({ $0.number == pill.number }) {
                report.covered += 1
            } else if let shells = coverShells(from: spot.vec2f, to: pill.pos) {
                if shells == 0 { report.plain += 1 } else { report.cover += 1 }
            } else {
                report.blocked += 1
            }
        }
        return report
    }
}
