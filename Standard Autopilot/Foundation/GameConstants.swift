//
//  GameConstants.swift
//  XBolo
//
//  Tank game constants mirrored from bolo.h for use in Swift brains.
//

import Foundation
import BoloKit

// MARK: - World

let kWorldWidth = 256
let kWorldHeight = 256

// MARK: - Tank Resources

let kMaxShells = 40
let kMaxArmor = 40
let kMaxMines = 40
let kMaxTrees = 40

// MARK: - Speeds (tiles per second)

let kTicksPerSec = 50
let kBoatMaxSpeed: Float = 3.125
let kRoadMaxSpeed: Float = 3.125
let kGrassMaxSpeed: Float = 2.34375
let kForestMaxSpeed: Float = 1.171875
let kRubbleMaxSpeed: Float = 0.5859375

/// The change in speed per second when the tank accelerates or brakes, in
/// tiles per second per second. This is ACCEL in bolo.h: the tank stops from
/// boat speed in 64 ticks.
let kTankAcceleration: Float = kBoatMaxSpeed * Float(kTicksPerSec) / 64.0

/// Returns the distance in tiles that the tank needs to stop from `speed`
/// (tiles per second) when it brakes. When the tank holds neither accelerate
/// nor brake, it keeps its speed.
func stoppingDistance(speed: Float) -> Float {
    return speed * speed / (2.0 * kTankAcceleration)
}

// MARK: - Shells

/// The speed of tank shells and pillbox shells, in tiles per second.
let kShellVelocity: Float = 6.25
/// The distance in tiles from the centre of a pillbox to the start of its
/// shell, in the direction of the flight. The shell passes through the tile of
/// its own pillbox.
let kPillShellStart: Float = 0.5
/// The highest turn rate of the tank on road, grass and in a boat, in
/// radians per second. It is half of this in forest, and
/// `kRoughTurnRateFactor` of this on river, swamp, crater and rubble.
let kRoadTurnRate: Float = 2.5
/// The part of `kRoadTurnRate` that the tank turns at on river, swamp, crater
/// and rubble: 0.75 radians per second.
let kRoughTurnRateFactor: Float = 0.3

let kMinRange: Float = 1.0
let kMaxRange: Float = 7.0

// MARK: - Thresholds for brain decision-making

let kLowShellsThreshold = 5

/// How much risk the brain takes for time. Use `alone` in a game without
/// opponents, and `withOpponents` in a race for bases.
struct RiskProfile {
    /// The armour at which the brain retreats to refuel.
    let retreatArmour: Int
    /// The highest factor by which a damaged tank fears pillbox fire more
    /// than a tank with full armour.
    let maxArmourFactor: Float

    /// A calm pillbox hits about every 2 seconds for 5 armour, so a retreat
    /// at 15 armour leaves a few seconds to get away.
    static let alone = RiskProfile(retreatArmour: 15, maxArmourFactor: 8)
    /// A respawn gives full stocks after 6 seconds, so in a race for bases a
    /// long trip to a base or a long detour costs more than the risk of a
    /// death. 10 armour still takes two hits, about 4 seconds of a calm
    /// pillbox's fire.
    static let withOpponents = RiskProfile(retreatArmour: 10, maxArmourFactor: 2)
}

// MARK: - Direction helpers

/// Returns the angle in radians of a tank heading from
/// `GSRobotGameState.tankheading` (0 to 15).
/// The game's angle convention: 0=East, PI/2=North(-Y), PI=West, 3PI/2=South.
func headingToRadians(_ heading: Int) -> Float {
    return Float(heading) * .pi / 8.0
}

// MARK: - Vec2f helpers

func distance(_ a: Vec2f, _ b: Vec2f) -> Float {
    let dx = a.x - b.x
    let dy = a.y - b.y
    return sqrtf(dx * dx + dy * dy)
}

func distanceSquared(_ a: Vec2f, _ b: Vec2f) -> Float {
    let dx = a.x - b.x
    let dy = a.y - b.y
    return dx * dx + dy * dy
}

/// Angle from point `from` to point `to` in radians.
/// Uses game coordinate system where Y increases downward.
func angleTo(from: Vec2f, to: Vec2f) -> Float {
    let dx = to.x - from.x
    let dy = to.y - from.y
    // atan2(-dy, dx) because Y is inverted in screen coords
    // This matches the game's internal angle convention
    return atan2f(-dy, dx)
}

/// Normalize an angle to [-PI, PI]
func normalizeAngle(_ angle: Float) -> Float {
    var a = angle
    while a > .pi { a -= 2 * .pi }
    while a < -.pi { a += 2 * .pi }
    return a
}

/// Make a Vec2f
func makeVec2f(_ x: Float, _ y: Float) -> Vec2f {
    return Vec2f(x: x, y: y)
}
