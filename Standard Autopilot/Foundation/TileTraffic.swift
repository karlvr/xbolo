//
//  TileTraffic.swift
//  Standard Autopilot
//
//  Counts how often the tank drives onto each tile.
//

import Foundation

/// Counts how often the tank drives onto each tile on foot.
///
/// The tiles that the tank crosses often and that slow it down are the best
/// places for roads. Call `record` once for each game state, for the whole
/// game: the counts stay after a death.
struct TileTraffic {
    /// The number of times that the tank drove onto each tile on foot.
    private(set) var counts: [TilePos: Int] = [:]
    /// The tile of the tank at the last call of `record`, or nil when the
    /// tank was in a boat then.
    private var lastTile: TilePos?

    /// Counts `tile` when the tank drove onto it on foot from another tile.
    /// `onFoot` is false while the tank is in a boat.
    mutating func record(_ tile: TilePos, onFoot: Bool) {
        defer { lastTile = onFoot ? tile : nil }
        guard onFoot, let last = lastTile, last != tile else { return }
        counts[tile, default: 0] += 1
    }

    /// Returns the number of times that the tank drove onto `tile` on foot.
    func count(at tile: TilePos) -> Int {
        return counts[tile] ?? 0
    }
}
