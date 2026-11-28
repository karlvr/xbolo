//
//  ClassicalFightController.swift
//  Standard Autopilot
//
//  The fight controller of rules and constants.
//

import Foundation
import BoloKit

/// A `FightController` that follows fixed rules.
///
/// It turns the gun to the point where a shell meets the enemy tank, keeps the
/// distance between `minRange` and `maxRange` by driving and braking, sets the
/// gun range a little past the meeting point, fires when the gun points at
/// the meeting point and the terrain does not stop the shell, and changes the
/// speed when a shell comes at the tank. `FightParameters` holds all its
/// constants. It keeps no state between ticks.
struct ClassicalFightController: FightController {
    let parameters: FightParameters
    private let aiming = AimingController()
    private let dodger: ShellDodger

    init(parameters: FightParameters = .active) {
        self.parameters = parameters
        dodger = ShellDodger(hitDistance: parameters.dodgeHitDistance, horizonMargin: parameters.dodgeHorizonMargin)
    }

    func act(on situation: FightSituation) -> FightAction {
        var action = FightAction()
        let dist = distance(situation.tank.position, situation.target.position)
        let diff = aim(at: situation.target, tank: situation.tank, into: &action)
        if dist > parameters.maxRange && abs(diff) < parameters.approachAngle {
            action.accelerate = true
        } else if dist < parameters.minRange || situation.tank.speed > parameters.maxSpeed {
            action.decelerate = true
        }
        fire(from: situation.tank, at: situation.enemies, shellPathIsClear: situation.shellPathIsClear, into: &action)
        dodge(situation, into: &action)
        return action
    }

    /// Turns the tank and sets the gun range to where a shell meets `enemy`,
    /// in `action`. Returns the angle in radians that is left to turn.
    @discardableResult
    func aim(at enemy: EnemyTank, tank: OwnTank, into action: inout FightAction) -> Float {
        let dist = distance(tank.position, enemy.position)
        let solution = lead(from: tank.position, enemy: enemy)
        // Keep the gun range a little past the point where the shell meets
        // the enemy.
        let wantedRange = min(kMaxRange, (solution?.distance ?? dist) + parameters.gunRangeMargin)
        if tank.gunRange < wantedRange - parameters.gunRaiseSlack {
            action.gunUp = true
        } else if tank.gunRange > wantedRange + parameters.gunLowerSlack {
            action.gunDown = true
        }
        let aimAngle = solution?.angle ?? angleTo(from: tank.position, to: enemy.position)
        let diff = normalizeAngle(aimAngle - tank.angle)
        let tolerance = solution.map { aiming.tankHitTolerance($0, radius: parameters.hitRadius) } ?? 0.1
        if diff > tolerance * parameters.turnDeadband {
            action.left = true
        } else if diff < -tolerance * parameters.turnDeadband {
            action.right = true
        }
        return diff
    }

    /// Fires, in `action`, when a shell from the gun of `tank` as it points
    /// now meets one of `enemies`, and raises the gun range for the first
    /// enemy in reach. `shellPathIsClear` returns true when the terrain does
    /// not stop a shell between two points.
    func fire(from tank: OwnTank, at enemies: [EnemyTank], shellPathIsClear: (Vec2f, Vec2f) -> Bool,
              into action: inout FightAction) {
        guard !action.fire, tank.gunReady, !tank.hasBoat else { return }
        for enemy in enemies {
            guard let solution = lead(from: tank.position, enemy: enemy), solution.distance <= kMaxRange else { continue }
            let error = abs(normalizeAngle(solution.angle - tank.angle))
            guard error < aiming.tankHitTolerance(solution, radius: parameters.hitRadius) else { continue }
            let meet = Vec2f(x: tank.position.x + cosf(solution.angle) * solution.distance,
                             y: tank.position.y - sinf(solution.angle) * solution.distance)
            guard shellPathIsClear(tank.position, meet) else { continue }
            if tank.gunRange >= solution.distance - parameters.fireRangeSlack {
                action.fire = true
                return
            }
            if !action.gunDown {
                action.gunUp = true
            }
            return
        }
    }

    /// Changes the speed keys of `action` when a shell will hit the tank.
    private func dodge(_ situation: FightSituation, into action: inout FightAction) {
        let current: ShellDodger.SpeedChange
        if action.accelerate && !action.decelerate {
            current = .accelerate
        } else if action.decelerate && !action.accelerate {
            current = .brake
        } else {
            current = .keep
        }
        guard let change = dodger.dodge(tank: situation.tank.position, heading: situation.tank.heading,
                                        speed: situation.tank.speed, shells: situation.shells, current: current) else { return }
        action.accelerate = change == .accelerate
        action.decelerate = change == .brake
    }

    /// Returns the shot at `enemy` from `from`, with the velocity of the
    /// enemy scaled by `leadScale`.
    private func lead(from: Vec2f, enemy: EnemyTank) -> AimingController.LeadSolution? {
        let scale = parameters.leadScale
        let velocity = scale == 1 ? enemy.velocity : Vec2f(x: enemy.velocity.x * scale, y: enemy.velocity.y * scale)
        return aiming.lead(from: from, target: enemy.position, velocity: velocity)
    }
}
