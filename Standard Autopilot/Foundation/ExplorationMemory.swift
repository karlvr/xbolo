//
//  ExplorationMemory.swift
//  Standard Autopilot
//
//  Remembers when the tank saw each part of the map, and which parts it could
//  not reach.
//

import Foundation

/// Remembers two things about exploration: the last time that each place of a
/// coarse grid was in view of the tank, and the chunks of the map where the
/// tank could not reach a place.
///
/// Call `noteView(from:at:)` on each step. A place counts as seen while it is
/// within `viewHalfWidth` tiles of the tank in each direction. Call
/// `noteFailure(of:at:)` when no path leads to a place of a chunk. The memory
/// of a failure ends after `failureMemoryTicks`, or when `forgetFailures()`
/// is called because the tank can reach more places than before, for example
/// when it has a boat.
struct ExplorationMemory {
    /// The distance in tiles between the places of the grid.
    static let placeSpacing = 8
    /// The distance in tiles from the tank within which a place counts as
    /// seen. The tank sees 14 tiles in each direction, and a place is a square
    /// of `placeSpacing` tiles around its centre.
    static let viewHalfWidth = 10
    /// The ticks after which a failure to reach a chunk is forgotten: 3
    /// minutes.
    static let failureMemoryTicks = 9000

    private static let columns = kWorldWidth / placeSpacing

    /// The tick at which each place was last in view, or -1 for a place that
    /// the tank never saw. The index is row times `columns` plus column.
    private var lastSeen = [Int](repeating: -1, count: columns * columns)
    /// The tick of the last failure to reach a place in each chunk.
    private var failures: [ChunkPos: Int] = [:]

    /// Returns the centre tile of the place that holds `tile`.
    static func place(containing tile: TilePos) -> TilePos {
        let half = placeSpacing / 2
        let column = min(max(tile.x / placeSpacing, 0), columns - 1)
        let row = min(max(tile.y / placeSpacing, 0), columns - 1)
        return TilePos(x: column * placeSpacing + half, y: row * placeSpacing + half)
    }

    private static func index(of place: TilePos) -> Int {
        let column = min(max(place.x / placeSpacing, 0), columns - 1)
        let row = min(max(place.y / placeSpacing, 0), columns - 1)
        return row * columns + column
    }

    /// Records that the places around `tank` are in view at tick `tick`.
    mutating func noteView(from tank: TilePos, at tick: Int) {
        let half = Self.placeSpacing / 2
        let firstColumn = max(0, (tank.x - Self.viewHalfWidth - half) / Self.placeSpacing)
        let lastColumn = min(Self.columns - 1, (tank.x + Self.viewHalfWidth) / Self.placeSpacing)
        let firstRow = max(0, (tank.y - Self.viewHalfWidth - half) / Self.placeSpacing)
        let lastRow = min(Self.columns - 1, (tank.y + Self.viewHalfWidth) / Self.placeSpacing)
        guard firstColumn <= lastColumn, firstRow <= lastRow else { return }
        for row in firstRow...lastRow {
            for column in firstColumn...lastColumn {
                let centre = TilePos(x: column * Self.placeSpacing + half, y: row * Self.placeSpacing + half)
                if abs(centre.x - tank.x) <= Self.viewHalfWidth && abs(centre.y - tank.y) <= Self.viewHalfWidth {
                    lastSeen[row * Self.columns + column] = tick
                }
            }
        }
    }

    /// Returns the ticks since the tank last had `place` in view at tick
    /// `tick`, or nil when it never did.
    func ticksSinceSeen(_ place: TilePos, at tick: Int) -> Int? {
        let seen = lastSeen[Self.index(of: place)]
        return seen < 0 ? nil : tick - seen
    }

    /// Records that no path led to a place of `chunk` at tick `tick`.
    mutating func noteFailure(of chunk: ChunkPos, at tick: Int) {
        failures[chunk] = tick
    }

    /// Returns true when the tank could not reach a place of `chunk` within
    /// `failureMemoryTicks` before tick `tick`.
    func hasFailed(_ chunk: ChunkPos, at tick: Int) -> Bool {
        guard let failed = failures[chunk] else { return false }
        return tick - failed < Self.failureMemoryTicks
    }

    /// Forgets all failures.
    mutating func forgetFailures() {
        failures.removeAll()
    }
}
