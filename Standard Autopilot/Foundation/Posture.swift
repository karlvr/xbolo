//
//  Posture.swift
//  Standard Autopilot
//
//  The stance of the brain towards the other players, on two axes.
//

import Foundation

/// The stance of the brain towards the other players, on two axes: what it
/// builds and how much risk the tank takes.
///
/// Use `Posture.choose` once for each step, and read the effects from the
/// properties. A posture changes with the threats that `ThreatWatch` reports,
/// and it does not keep state of its own.
struct Posture: Equatable {
    /// What the brain builds, and how fast it takes pillboxes.
    enum Strategy: Equatable {
        /// Take pillboxes fast. The tank keeps one carried pillbox to block
        /// shells, protects each base with one pillbox, and builds no fort.
        case quickExpansion
        /// Hold what the brain has against enemy tanks. The brain builds a
        /// fort, makes its pillboxes angry, and puts 2 pillboxes at the
        /// other bases.
        case attrition
    }

    /// How careful the tank is.
    enum Care: Equatable {
        /// The tank retreats early and fears pillboxes much.
        case careful
        /// The tank accepts more risk to save time.
        case fast

        /// The risk profile that the tank follows with this care.
        var risk: RiskProfile {
            switch self {
            case .careful: return .alone
            case .fast: return .withOpponents
            }
        }
    }

    /// The steps without an enemy tank within `ThreatWatch.sightDistance`
    /// after which opponents are far away: 1 minute.
    static let farEnemySteps = 3000
    /// The steps without a loss of a friendly base after which the opponents
    /// do not take bases: 2 minutes.
    static let noBaseLossSteps = 6000

    let strategy: Strategy
    let care: Care
    /// True when the tank carries pillboxes that it must put down. A
    /// pillbox that the tank drops when it dies goes to the enemy, so the
    /// tank is careful then, and it does not attack hostile bases. In quick
    /// expansion, the one pillbox that the tank keeps to block shells does
    /// not count.
    var carriesPills = false

    /// The posture for a game without opponents: quick expansion and care
    /// that is careful, because the fast risk profile doubles the deaths when
    /// no opponent makes time matter.
    static let alone = Posture(strategy: .quickExpansion, care: .careful)

    /// Returns the posture at `step`, for a tank that carries `carriedPills`
    /// pillboxes. Without opponents, it is `alone`. With opponents, it is
    /// quick expansion when no enemy tank was near and no friendly base was
    /// lost for long enough, and attrition otherwise. The care is fast in
    /// every game with opponents, except while the tank carries pillboxes
    /// to put down.
    static func choose(hasOpponents: Bool, threats: ThreatWatch, carriedPills: Int, at step: Int) -> Posture {
        guard hasOpponents else { return .alone }
        let enemyFar = (threats.stepsSinceEnemy(at: step) ?? Int.max) >= farEnemySteps
        let basesSafe = (threats.stepsSinceBaseLoss(at: step) ?? Int.max) >= noBaseLossSteps
        let strategy: Strategy = enemyFar && basesSafe ? .quickExpansion : .attrition
        let carries = carriedPills > (strategy == .quickExpansion ? 1 : 0)
        return Posture(strategy: strategy, care: carries ? .careful : .fast, carriesPills: carries)
    }

    /// The risk profile that the tank follows.
    var risk: RiskProfile { care.risk }

    /// True when the brain may attack a hostile base.
    var attacksBases: Bool { !carriesPills }

    /// True when the brain builds forts and makes its pillboxes angry.
    var buildsForts: Bool { strategy == .attrition }

    /// True when the tank keeps one carried pillbox to block shells, and
    /// does not put it down at a base.
    var keepsBlocker: Bool { strategy == .quickExpansion }

    /// The pillboxes that the builder puts around a base that is not in the
    /// group of a fort.
    var pillsPerBase: Int { strategy == .quickExpansion ? 1 : 2 }
}
