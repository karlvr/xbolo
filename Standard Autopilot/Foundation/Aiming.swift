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

    /// Aims and fires at a solid tile, such as a pillbox, that stops a shell
    /// on the way. The gun range only needs to reach the tile, so the gun goes
    /// to a range one tile past it.
    func aimAtSolid(tile: TilePos, gameState: GSRobotGameState) -> AimingOutput {
        var output = AimingOutput()
        let target = tile.vec2f
        let targetDist = distance(gameState.tankposition, target)
        let wantedRange = min(targetDist + 1.0, kMaxRange)
        if gameState.gunrange < wantedRange - 0.25 {
            output.gunup = true
        } else if gameState.gunrange > wantedRange + 0.75 {
            output.gundown = true
        }
        let desiredAngle = angleTo(from: gameState.tankposition, to: target)
        let angleDiff = abs(normalizeAngle(desiredAngle - gameState.tankangle))
        if angleDiff < hitTolerance(distance: targetDist)
            && shellEntryDistance(from: gameState.tankposition, to: tile) <= gameState.gunrange - Self.entryMargin {
            output.fire = true
        }
        return output
    }

    /// The distance that a shell must go into a tile to hit it. The game tests
    /// a shell every 0.14 tiles and at the end of its range.
    static let entryMargin: Float = 0.15

    /// Returns true when a shell from `from` toward the centre of `tile` can
    /// reach the tile at the longest gun range.
    func canReach(tile: TilePos, from: Vec2f) -> Bool {
        return shellEntryDistance(from: from, to: tile) <= kMaxRange - Self.entryMargin
    }

    /// Returns the distance from `from` to the point where a line toward the
    /// centre of `tile` enters the tile.
    func shellEntryDistance(from: Vec2f, to tile: TilePos) -> Float {
        let centre = tile.vec2f
        let length = distance(from, centre)
        guard length > 0.5 else { return 0 }
        let dx = (centre.x - from.x) / length
        let dy = (centre.y - from.y) / length
        // The slab method: the line enters the tile at the largest of the
        // distances at which it crosses the near edge in x and in y.
        var entry: Float = 0
        if abs(dx) > 1e-6 {
            let edge = dx > 0 ? Float(tile.x) : Float(tile.x + 1)
            entry = max(entry, (edge - from.x) / dx)
        }
        if abs(dy) > 1e-6 {
            let edge = dy > 0 ? Float(tile.y) : Float(tile.y + 1)
            entry = max(entry, (edge - from.y) / dy)
        }
        return entry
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
