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
    /// The hits for each second that an enemy tank lands on a tank that runs
    /// from it. In duels, a robot that follows hits about once in 7 seconds,
    /// and a person hits more often. A higher value makes the tank retreat
    /// early and lose time for its bases, so the value is near the robot.
    static let chaseHitsPerSecond: Float = 0.25
    /// The share of the shells that hit an enemy tank in a fight.
    static let shellAccuracy: Float = 0.5
    /// The most armour at which the tank retreats from an enemy tank.
    static let highestRetreatArmour: Float = 20
    /// The distance in tiles within which an enemy tank raises the retreat
    /// armour: the range of the fight and a margin of 2 tiles.
    static let raiseDistance: Float = 8
    /// The armour that one hit takes from a tank.
    static let hitArmour: Float = 5

    /// True when the threat is an enemy tank that hunts the tank.
    var isHunted: Bool {
        guard let threat = threat else { return false }
        return threat.distance <= Self.hunterDistance && threat.approach >= Self.leavingSpeed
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

    /// The hits that a retreat to the base costs, when the enemy follows to
    /// the base. It is 0 without an enemy that hunts.
    var flightHits: Float {
        guard isHunted, let tiles = baseTiles else { return 0 }
        return Self.chaseHitsPerSecond * tiles * RefuelPlanner.ticksPerTile / Float(kTicksPerSec)
    }

    /// The armour at which the tank retreats now. An enemy tank that hunts a
    /// weaker tank raises it to what the way to the base costs in hits, so
    /// that the tank starts early.
    var retreatArmour: Float {
        guard isHunted, !isAsStrong, let threat = threat, threat.distance <= Self.raiseDistance,
              threat.approach >= Self.closingSpeed else { return profileRetreatArmour }
        let needed = Self.hitArmour * (flightHits.rounded(.up) + 1)
        return max(profileRetreatArmour, min(Self.highestRetreatArmour, needed))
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
