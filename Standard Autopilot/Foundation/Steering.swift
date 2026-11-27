//
//  Steering.swift
//  XBolo
//
//  Converts high-level navigation goals into low-level tank commands.
//

import Foundation
import BoloKit

// MARK: - Steering Output

struct SteeringOutput {
    var accelerate = false
    var decelerate = false
    var left = false
    var right = false
}

// MARK: - Steering Controller

class SteeringController {

    /// The distance in tiles at which the tank counts as arrived at a target.
    private let arrivalRadius: Float = 0.3


    /// Steer the tank toward a target position.
    /// Returns steering commands (accelerate/brake/turn).
    /// - Parameter stopAtTarget: True when the tank must stop at the target,
    ///   so it brakes when it needs the rest of the distance to stop. False
    ///   when the target is a point to drive through.
    /// Returns true when the tank is in a boat on water and `tile` is land, so
    /// driving to `tile` lands the tank. A tank lands only when it hits the
    /// shore faster than the shore push (1.5625 tiles/s), so it must not brake
    /// before a landing.
    func isLanding(at tile: TilePos, gameState: GSRobotGameState) -> Bool {
        guard let w = world else { return false }
        return w.hasBoat && w.isWaterTile(at: tilePosFromVec2f(gameState.tankposition))
            && !w.isWaterTile(at: tile)
    }

    func steerToward(target: Vec2f, gameState: GSRobotGameState, stopAtTarget: Bool = false) -> SteeringOutput {
        var output = SteeringOutput()
        let tankPos = gameState.tankposition

        let dist = distance(tankPos, target)
        if dist < arrivalRadius && stopAtTarget {
            // Close enough to the goal, just brake. A point to drive through
            // can be this close too, for example a waypoint that the wall
            // nudge moved toward the tank, so the tank does not stop for it.
            output.decelerate = true
            return output
        }

        // Calculate desired angle to target
        let desiredAngle = angleTo(from: tankPos, to: target)

        // The direction that the tank moves in (0-15)
        let currentAngle = headingToRadians(Int(gameState.tankheading))

        // Calculate angular difference
        let angleDiff = normalizeAngle(desiredAngle - currentAngle)

        // Turn toward target.
        // The tank has 16 discrete headings (22.5° each). Use half a step as the
        // dead zone so we accept the nearest available heading without oscillating.
        let turnThreshold: Float = .pi / 16 // 11.25° — half a direction step
        if angleDiff > turnThreshold {
            output.left = true
        } else if angleDiff < -turnThreshold {
            output.right = true
        }

        // Accelerate if roughly facing target, brake if facing away
        let facingThreshold: Float = .pi / 3 // 60 degrees
        if abs(angleDiff) < facingThreshold {
            output.accelerate = true
            // Slow down near a goal when the tank still has to turn to it, so
            // it does not overshoot. A point to drive through keeps the speed.
            if stopAtTarget && dist < 2.0 && abs(angleDiff) > turnThreshold {
                output.accelerate = false
                output.decelerate = true
            }
        } else if abs(angleDiff) > .pi / 2 {
            // Facing away from target - brake and turn
            output.decelerate = true
        }

        // The tank keeps its speed until it brakes, so start to brake when
        // the stopping distance reaches the target, except for a landing.
        if stopAtTarget && output.accelerate
            && dist - arrivalRadius <= stoppingDistance(speed: gameState.tankspeed)
            && !isLanding(at: tilePosFromVec2f(target), gameState: gameState) {
            output.accelerate = false
            output.decelerate = true
        }

        return output
    }

    /// Reference to the world model for checking terrain near waypoints.
    var world: WorldModel?

    /// The index of the path segment that the tank followed last. It only
    /// moves forward, so on a U-shaped path the tank does not jump back to a
    /// segment that happens to be near.
    private var lastSegmentIdx = 0

    /// Reset path progress tracking (call when path changes).
    func resetPathProgress() {
        lastSegmentIdx = 0
    }

    /// The distance ahead along the path that the tank steers to, in tiles,
    /// near walls. It is small, so the tank keeps to the centre line of a
    /// corridor one tile wide.
    private let preciseLookahead: Float = 0.6

    /// Follow a path by steering to a point a short distance ahead of the
    /// tank along the line through the tile centres of the path.
    func followPath(_ path: PathResult, gameState: GSRobotGameState) -> SteeringOutput {
        let tankPos = gameState.tankposition
        let waypoints = path.waypoints

        guard let last = waypoints.last else {
            return SteeringOutput(decelerate: true)
        }
        if waypoints.count == 1 {
            return steerToward(target: last.vec2f, gameState: gameState, stopAtTarget: true)
        }

        // Find the segment nearest to the tank, from the last segment on.
        var segment = min(lastSegmentIdx, waypoints.count - 2)
        var along: Float = 0
        var bestDistSq = Float.infinity
        for i in segment...min(waypoints.count - 2, segment + 6) {
            let (t, distSq) = project(tankPos, waypoints[i].vec2f, waypoints[i + 1].vec2f)
            // On a near tie, prefer the later segment.
            if distSq <= bestDistSq + 0.01 {
                segment = i
                along = t
                bestDistSq = distSq
            }
        }
        lastSegmentIdx = segment

        // Steer to the point that is `lookahead` tiles further along the path.
        let precise = needsPrecision(waypoints, from: segment)
        let lookahead = precise ? preciseLookahead : min(2.5, max(1.0, gameState.tankspeed * 0.8))
        var point = lerp(waypoints[segment].vec2f, waypoints[segment + 1].vec2f, along)
        var remaining = lookahead
        var index = segment + 1
        var isPathEnd = false
        while true {
            let next = waypoints[index].vec2f
            let length = distance(point, next)
            if length >= remaining {
                point = lerp(point, next, remaining / length)
                break
            }
            remaining -= length
            point = next
            if index == waypoints.count - 1 {
                isPathEnd = true
                break
            }
            index += 1
        }

        var output = steerToward(target: point, gameState: gameState, stopAtTarget: isPathEnd)

        // Near walls, brake when the tank cannot slow down to the speed of the
        // next corner before it reaches it. The tank keeps its speed when it
        // does not accelerate, so this applies also while it only turns. A
        // landing never brakes.
        if precise, let corner = nextCorner(waypoints, from: segment, tankPos: tankPos) {
            // On slow terrain the tank turns more slowly, so it must be slower
            // for the same corner.
            let turnRate = min(world?.turnRate(at: tilePosFromVec2f(tankPos)) ?? kRoadTurnRate,
                               world?.turnRate(at: waypoints[corner.index]) ?? kRoadTurnRate)
            let cornerSpeed = speedForTurn(corner.angle) * turnRate / kRoadTurnRate
            let speed = gameState.tankspeed
            let neededDistance = (speed * speed - cornerSpeed * cornerSpeed) / (2 * kTankAcceleration)
            let landing = (segment + 1...corner.index).contains { isLanding(at: waypoints[$0], gameState: gameState) }
            if speed > cornerSpeed && neededDistance >= corner.distance && !landing {
                output.accelerate = false
                output.decelerate = true
            }
        }

        return output
    }

    /// Returns the speed in tiles per second at which the tank can make a
    /// turn of `angle` radians near walls. At the road turn rate (2.5 rad/s)
    /// a tank at speed v turns on a radius of v / 2.5 tiles. A corridor one
    /// tile wide leaves a radius of about 0.6 tiles for a right angle, so
    /// about 1.5 tiles per second.
    private func speedForTurn(_ angle: Float) -> Float {
        if angle < .pi / 8 { return kRoadMaxSpeed }
        if angle < .pi / 3 { return 2.5 }
        if angle < .pi * 2 / 3 { return 1.5 }
        return 0.8
    }

    /// Returns the next corner of the path after `segment`: the index of its
    /// waypoint, the distance from the tank along the path, and the angle of
    /// the turn. Only the next 4 waypoints count.
    private func nextCorner(_ waypoints: [TilePos], from segment: Int, tankPos: Vec2f) -> (index: Int, distance: Float, angle: Float)? {
        var dist = distance(tankPos, waypoints[segment + 1].vec2f)
        let lastIndex = min(waypoints.count - 2, segment + 4)
        guard segment + 1 <= lastIndex else { return nil }
        for i in (segment + 1)...lastIndex {
            let a = waypoints[i - 1], b = waypoints[i], c = waypoints[i + 1]
            let inAngle = atan2f(Float(b.y - a.y), Float(b.x - a.x))
            let outAngle = atan2f(Float(c.y - b.y), Float(c.x - b.x))
            let turn = abs(normalizeAngle(outAngle - inAngle))
            if turn > 0.01 {
                return (i, dist, turn)
            }
            dist += distance(b.vec2f, c.vec2f)
        }
        return nil
    }

    /// Returns true when the next few waypoints from `segment` are next to a
    /// wall or another impassable tile, or, in a boat, next to land. There the
    /// tank must keep to the centre line.
    private func needsPrecision(_ waypoints: [TilePos], from segment: Int) -> Bool {
        guard let w = world else { return false }
        for i in segment...min(waypoints.count - 1, segment + 3) {
            let wp = waypoints[i]
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let neighbor = TilePos(x: wp.x + dx, y: wp.y + dy)
                    if w.movementCost(at: neighbor) == nil { return true }
                    if w.hasBoat && w.isWaterTile(at: wp) && !w.isWaterTile(at: neighbor) { return true }
                }
            }
        }
        return false
    }

    /// Returns the position of `p` along the segment from `a` to `b`, from 0
    /// to 1, and the squared distance from `p` to that point.
    private func project(_ p: Vec2f, _ a: Vec2f, _ b: Vec2f) -> (t: Float, distSq: Float) {
        let abx = b.x - a.x, aby = b.y - a.y
        let lengthSq = abx * abx + aby * aby
        var t: Float = 0
        if lengthSq > 0 {
            t = min(max(((p.x - a.x) * abx + (p.y - a.y) * aby) / lengthSq, 0), 1)
        }
        let q = Vec2f(x: a.x + abx * t, y: a.y + aby * t)
        return (t, distanceSquared(p, q))
    }

    /// Returns the point at fraction `t` of the way from `a` to `b`.
    private func lerp(_ a: Vec2f, _ b: Vec2f, _ t: Float) -> Vec2f {
        return Vec2f(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}
