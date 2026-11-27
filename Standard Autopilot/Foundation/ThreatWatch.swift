//
//  ThreatWatch.swift
//  Standard Autopilot
//
//  Keeps the time of the last threat from other players.
//

import Foundation

/// Keeps the time of the last threat from other players: a tank of a player
/// who is not an ally near the tank, or a friendly base that changed owner.
///
/// Use `isQuiet(at:)` to choose between competitive play and play that only
/// proves the robot's speed: without opponents the game is always quiet. In a
/// game with opponents, the start counts as a threat, so the robot plays
/// competitively until it has seen `quietSteps` steps without a threat. Call
/// `update` once for each game state.
struct ThreatWatch {
    /// The distance from the tank within which an enemy tank is a threat.
    static let nearDistance: Float = 20
    /// The steps without a threat after which the game is quiet: 2 minutes.
    static let quietSteps = 6000

    /// The step of the last threat, or nil when there was none.
    private var lastThreatStep: Int?
    /// The friendly bases at the last update, by number.
    private var friendlyBases: Set<Int> = []
    /// True after the first update in a game with opponents.
    private var sawOpponents = false

    /// Records the threats in `world` at the step `step`, for a tank at
    /// `tank`.
    mutating func update(world: WorldModel, tank: Vec2f, step: Int) {
        let bases = Set(world.friendlyBases.map(\.number))
        defer { friendlyBases = bases }
        guard world.hasOpponents else { return }
        if !sawOpponents {
            sawOpponents = true
            lastThreatStep = step
        }
        let enemyNear = world.enemyTanks.contains { distance($0.position, tank) <= Self.nearDistance }
        let baseLost = !friendlyBases.subtracting(bases).isEmpty
        if enemyNear || baseLost {
            lastThreatStep = step
        }
    }

    /// Returns true when no other player has been a threat for
    /// `quietSteps` steps before `step`.
    func isQuiet(at step: Int) -> Bool {
        guard let last = lastThreatStep else { return true }
        return step - last >= Self.quietSteps
    }
}
