//
//  EnemyWatch.swift
//  Standard Autopilot
//
//  Estimates the armour of each enemy tank from the hits of the tank's shells.
//

import Foundation
import BoloKit

/// Estimates the armour of each enemy tank that the player sees, from the
/// shells of the player that hit it. The game does not show the armour of
/// another tank.
///
/// A new tank has 40 armour, and each hit takes 5. A tank that the player has
/// not seen for `forgetTicks` ticks counts as new again: it died and came
/// back, or it refuelled. Call `update` once for each game state. The estimate
/// misses hits that the player cannot see, such as the hits of an ally or of a
/// pillbox, so it is too high for a tank that others also shot.
struct EnemyWatch {
    /// The armour of a new tank.
    static let freshArmour: Float = 40
    /// The ticks without a sighting after which a tank counts as new: 6
    /// seconds, the time that a dead tank needs to come back.
    static let forgetTicks: Int32 = 300
    /// The distance in tiles from the centre of a tank within which a shell
    /// that ends its flight has hit the tank.
    static let hitDistance: Float = 0.75

    /// The estimated armour of one enemy tank and the tick of the last
    /// sighting.
    private struct Estimate {
        var armour: Float
        var lastSeen: Int32
    }

    /// A shell that was in flight on the last update.
    private struct FlyingShell {
        /// The position and the movement in one tick.
        var position: Vec2f
        var step: Vec2f
        /// True when the player's tank fired the shell.
        var ours: Bool
    }

    private var estimates: [Int: Estimate] = [:]
    private var flying: [FlyingShell] = []
    private var lastTick: Int32?

    /// The number of hits on enemy tanks that the player's shells made.
    private(set) var hitCount = 0

    /// Updates the estimates for the shells and the tanks of `gameState`.
    /// Returns the players whose tanks the shells of this player hit on this
    /// tick.
    @discardableResult
    mutating func update(gameState: GSRobotGameState, enemies: [EnemyTank]) -> [Int] {
        let tick = gameState.tick
        defer { lastTick = tick }
        for enemy in enemies {
            if let known = estimates[enemy.player], tick - known.lastSeen >= Self.forgetTicks {
                estimates[enemy.player] = nil
            }
            var estimate = estimates[enemy.player] ?? Estimate(armour: Self.freshArmour, lastSeen: tick)
            estimate.lastSeen = tick
            estimates[enemy.player] = estimate
        }
        let shells = UnsafeBufferPointer(start: gameState.shells, count: Int(gameState.shellscount))
        guard let last = lastTick, tick == last + 1, gameState.tankalive else {
            flying = shells.map { FlyingShell(position: $0.position, step: Self.step(of: $0), ours: false) }
            return []
        }
        // Match each shell of the last tick to the shell that moved on. A shell
        // that is gone has ended its flight.
        var seen = [Bool](repeating: false, count: shells.count)
        var next: [FlyingShell] = []
        var hit: [Int] = []
        for old in flying {
            let expected = Vec2f(x: old.position.x + old.step.x, y: old.position.y + old.step.y)
            if let index = shells.indices.first(where: { !seen[$0] && distance(shells[$0].position, expected) < 0.06 }) {
                seen[index] = true
                next.append(FlyingShell(position: shells[index].position, step: old.step, ours: old.ours))
            } else if old.ours, let enemy = enemies.first(where: { distance($0.position, expected) <= Self.hitDistance }) {
                hit.append(enemy.player)
                noteHit(on: enemy.player, at: tick)
            }
        }
        // A new shell is ours when it starts at the muzzle of the tank.
        let tank = gameState.tankposition
        for index in shells.indices where !seen[index] {
            let position = shells[index].position
            let nearest = enemies.map { distance($0.position, position) }.min() ?? .infinity
            let ours = distance(position, tank) < 0.9 && distance(position, tank) < nearest
            next.append(FlyingShell(position: position, step: Self.step(of: shells[index]), ours: ours))
        }
        flying = next
        return hit
    }

    /// Returns the estimated armour of the tank of `player`.
    func armour(of player: Int, at tick: Int32) -> Float {
        guard let estimate = estimates[player], tick - estimate.lastSeen < Self.forgetTicks else {
            return Self.freshArmour
        }
        return estimate.armour
    }

    private mutating func noteHit(on player: Int, at tick: Int32) {
        hitCount += 1
        var estimate = estimates[player] ?? Estimate(armour: Self.freshArmour, lastSeen: tick)
        estimate.armour -= 5
        // A tank with less than 0 armour died, and the next tank is new.
        if estimate.armour < 0 { estimate.armour = Self.freshArmour }
        estimate.lastSeen = tick
        estimates[player] = estimate
    }

    /// Returns the movement of `shell` in one tick, in tiles.
    private static func step(of shell: Shell) -> Vec2f {
        let perTick = kShellVelocity / Float(kTicksPerSec)
        return Vec2f(x: cosf(shell.direction) * perTick, y: -sinf(shell.direction) * perTick)
    }
}
