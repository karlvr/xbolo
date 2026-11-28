//
//  FightOrFlight.swift
//  Standard Autopilot
//
//  Decides between a retreat and a fight when an enemy tank is near.
//

import Foundation

/// An enemy tank that endangers the tank: it is within reach of its gun, or
/// it comes to it.
struct TankThreat {
    /// The number of the player.
    let player: Int
    /// The distance in tiles to the tank.
    let distance: Float
    /// The speed in tiles per second at which the enemy moves towards the
    /// tank. It is negative when the enemy moves away.
    let approach: Float
    /// The estimated armour of the enemy tank (see `EnemyWatch`).
    let armour: Float
    /// The hits for each second that the enemy tanks that hunt the tank land
    /// on it in all while they chase it (see `ChaseWatch`). With more than one
    /// hunter, it is the sum of their rates.
    let chaseRate: Float
    /// True when the tank has a clear shot at the enemy within the range at
    /// which it fights.
    let canShoot: Bool
}

/// What the tank does about an enemy tank that is near.
enum TankAdvice: Equatable {
    /// Nothing special: the rules of the profile hold.
    case carryOn
    /// Retreat to a base now.
    case retreat
    /// Turn and fight. A retreat would take hits in the back all the way, or
    /// the tank is stronger than the enemy.
    case fight
}

/// Weighs a retreat against a fight for a tank with an enemy tank near.
///
/// A tank that runs from an enemy tank that follows takes hits in the back
/// and fires none. A tank that fights fires as much as the enemy. So the
/// tank runs when it can reach a base with the armour that it has, and it
/// fights when it is as strong as the enemy or when the way to the base is
/// longer than its armour lasts. Make one value for each step, and read
/// `retreatArmour` and `advice`.
struct FightOrFlight {
    /// The armour of the tank.
    let armour: Float
    /// The shells of the tank.
    let shells: Float
    /// The enemy tank, or nil when none is near enough to matter.
    let threat: TankThreat?
    /// The tiles to the base to refuel on, or nil when the tank has none.
    let baseTiles: Float?
    /// The armour at which the profile of the tank retreats.
    let profileRetreatArmour: Float

    /// The distance from the tank, in tiles, within which an enemy tank
    /// endangers it: the reach of the gun and a margin of 4 tiles.
    static let hunterDistance: Float = kMaxRange + 4
    /// The speed in tiles per second below which an enemy tank that moves away
    /// no longer counts as a threat.
    static let leavingSpeed: Float = -0.5
    /// The speed in tiles per second at which an enemy tank must move towards
    /// the tank to raise its retreat armour.
    static let closingSpeed: Float = 0.3
    /// The hits for each second of chase for which the retreat armour of the
    /// profile is tuned: the rate that a robot lands in duels, from the
    /// measure of `ChaseWatch`. An enemy that hits more often raises the
    /// retreat armour, and an enemy that hits less often does not.
    static let profileChaseRate: Float = ChaseWatch.priorRate
    /// The share of the shells that hit an enemy tank in a fight.
    static let shellAccuracy: Float = 0.5
    /// The most armour at which the tank retreats from an enemy tank.
    static let highestRetreatArmour: Float = 20
    /// The distance in tiles within which an enemy tank raises the retreat
    /// armour: the range of the fight and a margin of 2 tiles.
    static let raiseDistance: Float = 8
    /// The armour that one hit takes from a tank.
    static let hitArmour: Float = 5

    /// Returns true when an enemy tank at `distance` tiles that moves
    /// towards the tank at `approach` tiles a second hunts the tank.
    static func isHunter(distance: Float, approach: Float) -> Bool {
        return distance <= hunterDistance && approach >= leavingSpeed
    }

    /// True when the threat is an enemy tank that hunts the tank.
    var isHunted: Bool {
        guard let threat = threat else { return false }
        return Self.isHunter(distance: threat.distance, approach: threat.approach)
    }

    /// The hits that the tank can take before it dies.
    var hitsLeft: Float { (armour / Self.hitArmour).rounded(.down) + 1 }

    /// The hits that the enemy tank can take before it dies, by the estimate.
    var enemyHitsLeft: Float { ((threat?.armour ?? EnemyWatch.freshArmour) / Self.hitArmour).rounded(.down) + 1 }

    /// True when the tank has the shells to kill the enemy tank and as many
    /// hits left as the enemy.
    var isAsStrong: Bool {
        return hitsLeft >= enemyHitsLeft && shells >= enemyHitsLeft / Self.shellAccuracy
    }

    /// Returns the hits that a retreat to the base costs when the enemy tank
    /// lands `rate` hits for each second of the way. It is 0 without an enemy
    /// that hunts.
    private func hitsOnFlight(atRate rate: Float) -> Float {
        guard isHunted, let tiles = baseTiles else { return 0 }
        return rate * tiles * RefuelPlanner.ticksPerTile / Float(kTicksPerSec)
    }

    /// The hits that a retreat to the base costs, when the enemy follows to
    /// the base and lands hits at its measured rate.
    var flightHits: Float { hitsOnFlight(atRate: threat?.chaseRate ?? 0) }

    /// The hits that a retreat to the base costs beyond the hits that the
    /// profile of the tank already counts: the enemy lands hits above
    /// `profileChaseRate`. It is 0 for an enemy that hits at that rate or
    /// less.
    var extraFlightHits: Float { hitsOnFlight(atRate: max(0, (threat?.chaseRate ?? 0) - Self.profileChaseRate)) }

    /// The armour at which the tank retreats now. An enemy tank that hunts a
    /// weaker tank and lands hits above `profileChaseRate` raises it by the
    /// armour of the extra hits that the way to the base costs, so that the
    /// tank starts early. An enemy that hits at that rate or less leaves the
    /// armour of the profile.
    var retreatArmour: Float {
        guard isHunted, !isAsStrong, let threat = threat, threat.distance <= Self.raiseDistance,
              threat.approach >= Self.closingSpeed else { return profileRetreatArmour }
        return max(profileRetreatArmour, min(Self.highestRetreatArmour, profileRetreatArmour + Self.hitArmour * extraFlightHits))
    }

    /// What the tank does about the enemy tank now.
    var advice: TankAdvice {
        guard let threat = threat, isHunted else { return .carryOn }
        if threat.canShoot && isAsStrong {
            return .fight
        }
        guard armour <= retreatArmour else { return .carryOn }
        // A retreat that costs more hits than the tank has left only gives the
        // enemy free hits.
        if threat.canShoot && shells >= EnemyWatch.freshArmour / Self.hitArmour && flightHits >= hitsLeft - 1 {
            return .fight
        }
        return .retreat
    }
}
