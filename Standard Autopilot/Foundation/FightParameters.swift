//
//  FightParameters.swift
//  Standard Autopilot
//
//  The constants of the classical fight controller.
//

import Foundation

/// The constants of `ClassicalFightController`: the distances that the tank
/// keeps, the angles at which it turns and drives, the rules of the gun and
/// the dodge of shells. They are one value so that a search can change them
/// together.
struct FightParameters: Equatable {
    /// The distance in tiles below which the tank brakes.
    var minRange: Float
    /// The distance in tiles above which the tank drives towards the enemy.
    var maxRange: Float
    /// The speed in tiles per second above which the tank brakes.
    var maxSpeed: Float
    /// The angle in radians between the heading and the enemy within which the
    /// tank drives towards it.
    var approachAngle: Float
    /// The tiles by which the gun range goes past the point where the shell
    /// meets the enemy.
    var gunRangeMargin: Float
    /// The tiles by which the gun range may fall short of the wanted range
    /// before the gun goes up.
    var gunRaiseSlack: Float
    /// The tiles by which the gun range may pass the wanted range before the
    /// gun goes down.
    var gunLowerSlack: Float
    /// The radius in tiles of the tank for a hit. The tank fires when the gun
    /// points within the angle that this radius gives at the distance of the
    /// meeting point.
    var hitRadius: Float
    /// The part of the firing angle within which the tank does not turn.
    var turnDeadband: Float
    /// The tiles by which the gun range may fall short of the distance to the
    /// meeting point when the tank fires.
    var fireRangeSlack: Float
    /// The factor on the velocity of the enemy in the aim: 1 aims where the
    /// enemy goes when it keeps its velocity, 0 aims at where it stands.
    var leadScale: Float
    /// The distance in tiles between a shell and the tank below which the
    /// dodge counts a hit. 0 switches the dodge off.
    var dodgeHitDistance: Float
    /// The seconds that the dodge looks ahead beyond the flight of a pillbox
    /// shell over its range.
    var dodgeHorizonMargin: Float

    /// The names of the values, with the key path of each. Use this table to
    /// set the values by name.
    static let fields: [(name: String, path: WritableKeyPath<FightParameters, Float>)] = [
        ("minRange", \.minRange), ("maxRange", \.maxRange), ("maxSpeed", \.maxSpeed),
        ("approachAngle", \.approachAngle), ("gunRangeMargin", \.gunRangeMargin),
        ("gunRaiseSlack", \.gunRaiseSlack), ("gunLowerSlack", \.gunLowerSlack), ("hitRadius", \.hitRadius),
        ("turnDeadband", \.turnDeadband), ("fireRangeSlack", \.fireRangeSlack), ("leadScale", \.leadScale),
        ("dodgeHitDistance", \.dodgeHitDistance), ("dodgeHorizonMargin", \.dodgeHorizonMargin),
    ]

    /// The values that the robot plays with: `initial`, with the changes from
    /// a JSON file in a tuning build (see `overridden()`).
    static let active = FightParameters.initial.overridden()

    /// The values of the normal build. `Simulator/tune-fight.py` searches for
    /// better values in arena fights. The best values of its first search won
    /// about 90% of arena fights against these, but they did not hold more
    /// bases in full games, so these stay.
    static let initial = FightParameters(
        minRange: 3.5, maxRange: 5.5, maxSpeed: 1.5, approachAngle: .pi / 4,
        gunRangeMargin: 0.5, gunRaiseSlack: 0.25, gunLowerSlack: 0.75, hitRadius: 0.3,
        turnDeadband: 0.5, fireRangeSlack: 0, leadScale: 1,
        dodgeHitDistance: 0.6, dodgeHorizonMargin: ShellDodger.standardHorizonMargin)

    /// Returns these values, or in a tuning build the values with the changes
    /// from the JSON file that the environment variable `XBFIGHTPARAMS` names.
    /// A robot without the compilation condition `FIGHT_TUNING` returns these
    /// values and reads no file.
    func overridden() -> FightParameters {
        #if FIGHT_TUNING
        guard let path = ProcessInfo.processInfo.environment["XBFIGHTPARAMS"],
              let data = FileManager.default.contents(atPath: path),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Double] else { return self }
        var result = self
        for (name, value) in object {
            guard let field = Self.fields.first(where: { $0.name == name }) else {
                NSLog("[Brain] Unknown fight parameter %@", name)
                continue
            }
            result[keyPath: field.path] = Float(value)
        }
        return result
        #else
        return self
        #endif
    }
}
