//
//  RespawnModel.swift
//  Standard Autopilot
//
//  What a death costs the tank, and what a new tank gets.
//

import Foundation

/// Models the respawn of the tank from what a player sees: the stocks of the
/// tank at each spawn and the places where it spawned.
///
/// A dead tank comes back after `respawnTicks` at one of the starts of the
/// map. The stocks of a new tank depend on the game type, which the player
/// does not read. A player learns them from the stocks that the tank has at a
/// spawn: call `noteSpawn(at:shells:)` for each spawn, the first spawn of the
/// game too. `deathRefuels` is true when a new tank has the shells to attack.
/// A new tank has full armour in every game type.
///
/// The game chooses a start at random, with a weight for each start. A start
/// within 8.5 tiles of a pillbox of another player has no weight. A start
/// within 8.5 tiles of a neutral or friendly base has weight 3, and within
/// 17 tiles it has weight 2. Other starts have weight 1. `expectedDistance`
/// uses these weights for the starts that the tank has seen.
struct RespawnModel {
    /// The ticks between a death and the next spawn: 6 seconds.
    static let respawnTicks = 300
    /// The shells with which a new tank can attack a pillbox.
    static let attackShells: Int32 = 20
    /// The distance in tiles from a start within which a pillbox of another
    /// player keeps the game from using the start.
    static let pillExclusionDistance: Float = 8.5
    /// The distances in tiles from a start within which a neutral or friendly
    /// base raises its weight to 3 and to 2.
    static let nearBaseDistance: Float = 8.5
    static let farBaseDistance: Float = 17

    /// The starts where the tank has spawned.
    private(set) var points: Set<TilePos> = []
    /// The shells of the tank at its last spawn, or nil before the first.
    private(set) var lastSpawnShells: Int32?

    /// Records a spawn of the tank at `tile`, with `shells` shells.
    mutating func noteSpawn(at tile: TilePos, shells: Int32) {
        points.insert(tile)
        lastSpawnShells = shells
    }

    /// True when the last spawn gave the tank the shells to attack a
    /// pillbox. It is false before the first spawn.
    var deathRefuels: Bool {
        guard let shells = lastSpawnShells else { return false }
        return shells >= Self.attackShells
    }

    /// Returns the weight of the start `start` as the game gives it, for the
    /// pillboxes at `pills` that belong to other players and the bases at
    /// `bases` that are neutral or friendly. With `excludingPills` false,
    /// the pillboxes do not count: the game uses these weights when each
    /// start is next to a pillbox.
    private static func weight(of start: TilePos, pills: [TilePos], bases: [TilePos], excludingPills: Bool) -> Float {
        if excludingPills && pills.contains(where: { $0.floatDistance(to: start) < pillExclusionDistance }) {
            return 0
        }
        var weight: Float = 1
        for base in bases {
            let distance = base.floatDistance(to: start)
            if distance < nearBaseDistance {
                weight = max(weight, 3)
            } else if distance < farBaseDistance {
                weight = max(weight, 2)
            }
        }
        return weight
    }

    /// Returns the expected distance in tiles from the start of the next
    /// spawn to `tile`, or nil when the tank has seen no start. `pills` are
    /// the tiles of the pillboxes of other players, and `bases` the tiles of
    /// the neutral and friendly bases.
    func expectedDistance(to tile: TilePos, pills: [TilePos], bases: [TilePos]) -> Float? {
        guard !points.isEmpty else { return nil }
        var weights = points.map { Self.weight(of: $0, pills: pills, bases: bases, excludingPills: true) }
        if weights.allSatisfy({ $0 == 0 }) {
            weights = points.map { Self.weight(of: $0, pills: pills, bases: bases, excludingPills: false) }
        }
        let total = weights.reduce(0, +)
        guard total > 0 else { return nil }
        let weighted = zip(points, weights).reduce(Float(0)) { $0 + $1.1 * $1.0.floatDistance(to: tile) }
        return weighted / total
    }

    /// Returns the cost in ticks of a death at a place `tile`: the wait for
    /// the respawn and the drive from the expected start back to `tile`, in
    /// straight tiles. The drive is 0 when the tank has seen no start.
    func deathCost(returningTo tile: TilePos, pills: [TilePos], bases: [TilePos], ticksPerTile: Float) -> Float {
        let drive = expectedDistance(to: tile, pills: pills, bases: bases) ?? 0
        return Float(Self.respawnTicks) + drive * ticksPerTile
    }
}
