//
//  ThreatWatch.swift
//  Standard Autopilot
//
//  Keeps the times of the last threats from other players.
//

import Foundation

/// Keeps the steps of the last two kinds of threat from other players: an
/// enemy tank within `sightDistance` of the tank, and a friendly base that
/// changed owner. An enemy tank is a tank of a player who is not an ally.
///
/// Call `update` once for each game state. Read the time since each kind of
/// threat with `stepsSinceEnemy(at:)` and `stepsSinceBaseLoss(at:)`. In a game
/// without opponents there is no threat, so both readings are nil. In a game
/// with opponents, the first update counts as both kinds of threat, because
/// the positions of the opponents are not known yet.
struct ThreatWatch {
    /// The distance in tiles from the tank within which an enemy tank counts
    /// as a threat.
    static let sightDistance: Float = 30

    /// The step of the last enemy tank within `sightDistance`, or nil when
    /// there was none.
    private var lastEnemyStep: Int?
    /// The step of the last loss of a friendly base, or nil when there was
    /// none.
    private var lastBaseLossStep: Int?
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
            lastEnemyStep = step
            lastBaseLossStep = step
        }
        if world.enemyTanks.contains(where: { distance($0.position, tank) <= Self.sightDistance }) {
            lastEnemyStep = step
        }
        if !friendlyBases.subtracting(bases).isEmpty {
            lastBaseLossStep = step
        }
    }

    /// Returns the steps from the last enemy tank within `sightDistance` to
    /// `step`, or nil when there was none.
    func stepsSinceEnemy(at step: Int) -> Int? {
        return lastEnemyStep.map { step - $0 }
    }

    /// Returns the steps from the last loss of a friendly base to `step`, or
    /// nil when there was none.
    func stepsSinceBaseLoss(at step: Int) -> Int? {
        return lastBaseLossStep.map { step - $0 }
    }
}
