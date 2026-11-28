//
//  ShellDodger.swift
//  XBolo
//
//  Predicts shell hits and chooses a change of speed that makes them miss.
//

import Foundation
import BoloKit

/// Chooses a change of speed that makes approaching shells miss the tank.
///
/// A pillbox aims where the tank will be if it keeps its velocity, so a change
/// of speed during the flight of a shell makes the shell miss. The dodger
/// changes only the speed, so the turn commands of the steering stay as they
/// are. Use `dodge` after the steering has chosen its command.
struct ShellDodger {

    /// A change of speed for the next tick.
    enum SpeedChange {
        case brake
        case keep
        case accelerate
    }

    /// The distance in tiles between a shell and the centre of the tank below
    /// which the shell hits. The tank radius is 0.375 tiles; the rest is a
    /// margin for the rounding of the heading.
    let hitDistance: Float = 0.6

    /// How far ahead the dodger looks, in seconds: the flight time of a
    /// pillbox shell over its whole range, with a margin of 0.15 seconds.
    let horizon: Float = (WorldModel.pillRange - kPillShellStart) / kShellVelocity + 0.15

    /// Returns the speed change that makes the shells miss by the most, or nil
    /// when `current`, the speed change of the steering, already misses.
    func dodge(gameState: GSRobotGameState, current: SpeedChange) -> SpeedChange? {
        let shells = approachingShells(gameState)
        if shells.isEmpty { return nil }
        if closestApproach(shells, gameState: gameState, change: current) >= hitDistance { return nil }

        var best = current
        var bestDistance = closestApproach(shells, gameState: gameState, change: current)
        for change in [SpeedChange.brake, .keep, .accelerate] where change != current {
            let d = closestApproach(shells, gameState: gameState, change: change)
            if d > bestDistance {
                best = change
                bestDistance = d
            }
        }
        return best == current ? nil : best
    }

    /// Returns the shells whose distance to the tank decreases, as their
    /// position and velocity in tiles per second.
    private func approachingShells(_ gameState: GSRobotGameState) -> [(position: Vec2f, velocity: Vec2f)] {
        let tank = gameState.tankposition
        let shells = UnsafeBufferPointer(start: gameState.shells, count: Int(gameState.shellscount))
        var result: [(position: Vec2f, velocity: Vec2f)] = []
        for shell in shells {
            let velocity = Vec2f(x: cosf(shell.direction) * kShellVelocity, y: -sinf(shell.direction) * kShellVelocity)
            let toTank = Vec2f(x: tank.x - shell.position.x, y: tank.y - shell.position.y)
            let closing = toTank.x * velocity.x + toTank.y * velocity.y
            let reach = kShellVelocity * horizon + hitDistance
            if closing > 0 && distanceSquared(tank, shell.position) < reach * reach {
                result.append((shell.position, velocity))
            }
        }
        return result
    }

    /// Returns the smallest distance between the tank and the shells over the
    /// horizon, when the tank makes `change` for the whole time.
    private func closestApproach(_ shells: [(position: Vec2f, velocity: Vec2f)], gameState: GSRobotGameState,
                                 change: SpeedChange) -> Float {
        let dt = 1.0 / Float(kTicksPerSec)
        let steps = Int(horizon / dt)
        let angle = headingToRadians(Int(gameState.tankheading))
        let direction = Vec2f(x: cosf(angle), y: -sinf(angle))
        let acceleration: Float
        switch change {
        case .brake: acceleration = -kTankAcceleration
        case .keep: acceleration = 0
        case .accelerate: acceleration = kTankAcceleration
        }
        let maxSpeed = max(gameState.tankspeed, kRoadMaxSpeed)

        var tank = gameState.tankposition
        var speed = gameState.tankspeed
        var closest = Float.infinity
        for step in 0...steps {
            let t = Float(step) * dt
            for shell in shells {
                let p = Vec2f(x: shell.position.x + shell.velocity.x * t, y: shell.position.y + shell.velocity.y * t)
                closest = min(closest, distance(p, tank))
            }
            speed = min(max(speed + acceleration * dt, 0), maxSpeed)
            tank.x += direction.x * speed * dt
            tank.y += direction.y * speed * dt
        }
        return closest
    }
}
