//
//  Aiming.swift
//  XBolo
//
//  Gun targeting and firing control.
//

import Foundation
import BoloKit

// MARK: - Aiming Output

struct AimingOutput {
    var gunup = false
    var gundown = false
    var fire = false
}

// MARK: - Aiming Controller

class AimingController {

    /// Returns the largest angle in radians between the gun and the direction
    /// to a target `distance` tiles away for which a shell still hits the
    /// target's tile. It leaves a margin of 0.1 tiles inside the tile edge.
    func hitTolerance(distance: Float) -> Float {
        return atanf(0.4 / max(distance, 0.4))
    }

    /// Aim and fire at a stationary target position (e.g., a base or pillbox tile).
    func aimAtStationary(target: Vec2f, gameState: GSRobotGameState) -> AimingOutput {
        var output = AimingOutput()
        let tankPos = gameState.tankposition

        let targetDist = distance(tankPos, target)

        // Check if target is within shell range
        if targetDist > kMaxRange || targetDist < kMinRange {
            return output // Out of range, don't fire
        }

        let currentRange = gameState.gunrange

        // Adjust range to match target distance
        let rangeDiff = targetDist - currentRange
        let rangeThreshold: Float = 0.5

        if rangeDiff > rangeThreshold {
            output.gunup = true
        } else if rangeDiff < -rangeThreshold {
            output.gundown = true
        }

        // Shells fire along the exact gun angle, not the rounded heading.
        let desiredAngle = angleTo(from: tankPos, to: target)
        let angleDiff = abs(normalizeAngle(desiredAngle - gameState.tankangle))

        // Fire when a shell hits the target's tile and the range is close
        if angleDiff < hitTolerance(distance: targetDist) && abs(rangeDiff) < 1.0 {
            output.fire = true
        }

        return output
    }

    /// Aim at a moving tank with lead prediction.
    func aimAtTank(tank: Tank, gameState: GSRobotGameState) -> AimingOutput {
        // For now, just aim at current position.
        // Lead prediction would need velocity info we don't have from the Tank struct.
        return aimAtStationary(target: tank.position, gameState: gameState)
    }

    /// Check if a target position is roughly in our line of fire.
    func isTargetInFiringArc(target: Vec2f, gameState: GSRobotGameState, arcRadians: Float = .pi / 6) -> Bool {
        let desiredAngle = angleTo(from: gameState.tankposition, to: target)
        let angleDiff = abs(normalizeAngle(desiredAngle - gameState.tankangle))
        return angleDiff < arcRadians
    }

    /// Get the distance from the tank to a target.
    func distanceToTarget(_ target: Vec2f, gameState: GSRobotGameState) -> Float {
        return distance(gameState.tankposition, target)
    }
}
