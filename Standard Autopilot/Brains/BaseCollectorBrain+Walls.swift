//
//  BaseCollectorBrain+Walls.swift
//  Standard Autopilot
//
//  Shoots walls on the path to rubble.
//

import Foundation
import BoloKit

extension BaseCollectorBrain {

    // MARK: - Walls

    /// The shells that the tank needs to plan a path through walls.
    var wallBreakMinShells: Int32 { 10 }
    /// The distance from a wall on the path within which the tank stops and
    /// shoots it.
    var wallShootDistance: Float { 3.0 }
    /// The distance along the path within which the brain looks for a wall.
    var wallLookAhead: Float { 5.0 }

    /// Follows `path`. When a wall on the path is near, the tank stops and
    /// shoots it to rubble first.
    func followPathBreakingWalls(_ path: PathResult, cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        if let wall = nextWall(on: path, gameState: gameState) {
            let dist = distance(gameState.tankposition, wall.vec2f)
            if dist <= wallShootDistance && gameState.tankhasboat == 0
                && world.shellPathIsClear(from: gameState.tankposition, to: wall) {
                shoot(wall: wall, cmd: cmd, gameState: gameState)
                return
            }
        }
        applySteeringToCmd(steering.followPath(path, gameState: gameState), cmd: cmd)
    }

    /// Stops the tank, turns it toward `wall`, sets the gun range and fires
    /// when the gun points at the wall. Call this when a clear line of fire
    /// leads to `wall` and the tank is in range.
    func shoot(wall: TilePos, cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        let dist = distance(gameState.tankposition, wall.vec2f)
        cmd.decelerate = true
        let diff = normalizeAngle(angleTo(from: gameState.tankposition, to: wall.vec2f) - gameState.tankangle)
        let turnThreshold = aiming.hitTolerance(distance: dist) / 2
        if diff > turnThreshold {
            cmd.left = true
        } else if diff < -turnThreshold {
            cmd.right = true
        }
        let aim = aiming.aimAtSolid(tile: wall, gameState: gameState)
        cmd.gunup = aim.gunup
        cmd.gundown = aim.gundown
        cmd.fire = aim.fire
    }

    /// Returns the first wall on `path` that is within `wallLookAhead` tiles
    /// of the tank, or nil. Walls that the tank passed are rubble.
    func nextWall(on path: PathResult, gameState: GSRobotGameState) -> TilePos? {
        for waypoint in path.waypoints where world.isWall(at: waypoint) {
            return distance(gameState.tankposition, waypoint.vec2f) <= wallLookAhead ? waypoint : nil
        }
        return nil
    }

}
