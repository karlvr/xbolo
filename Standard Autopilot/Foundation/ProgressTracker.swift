//
//  ProgressTracker.swift
//  XBolo
//
//  Detects when the tank cannot make progress while it tries to drive.
//

import Foundation
import BoloKit

/// Detects a stuck tank from its position, the game tick and the obstruction
/// flag.
///
/// Call `update` once for each game state. The tracker counts time in game
/// ticks, so it gives the same result when the robot skips ticks. It counts
/// only while the robot tries to drive, so a tank that waits on purpose, for
/// example to refuel, is not stuck.
struct ProgressTracker {

    /// The distance in tiles from the anchor point that counts as progress.
    let progressDistance: Float = 0.5

    /// The number of ticks that the tank can be obstructed without progress
    /// before it is stuck (1 second).
    let obstructedLimit: Int32 = 50

    /// The number of ticks that the tank can drive without progress before it
    /// is stuck (6 seconds), also when nothing obstructs it.
    let noProgressLimit: Int32 = 300

    /// The position and tick of the last progress.
    private var anchor: (position: Vec2f, tick: Int32)?

    /// The tick at which the current obstruction started, or nil when the
    /// tank is not obstructed.
    private var obstructedSince: Int32?

    /// Forgets the progress so far. Use this when the tank respawns or the
    /// robot starts a new goal.
    mutating func reset() {
        anchor = nil
        obstructedSince = nil
    }

    /// Records one game state, and returns true when the tank is stuck.
    /// - Parameters:
    ///   - position: The position of the tank.
    ///   - tick: The game tick of the state.
    ///   - tryingToMove: True when the robot tries to drive somewhere, and
    ///     false while it waits on purpose.
    ///   - obstructed: True when terrain stopped the tank on the last tick.
    mutating func update(position: Vec2f, tick: Int32, tryingToMove: Bool, obstructed: Bool) -> Bool {
        guard tryingToMove, let current = anchor else {
            anchor = (position, tick)
            obstructedSince = nil
            return false
        }

        if distance(position, current.position) > progressDistance {
            anchor = (position, tick)
        }

        if obstructed {
            if obstructedSince == nil {
                obstructedSince = tick
            }
        } else {
            obstructedSince = nil
        }

        let ticksWithoutProgress = tick &- (anchor?.tick ?? tick)
        if let since = obstructedSince,
           tick &- since >= obstructedLimit, ticksWithoutProgress >= obstructedLimit {
            return true
        }
        return ticksWithoutProgress >= noProgressLimit
    }
}
