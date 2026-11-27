//
//  PillHeat.swift
//  Standard Autopilot
//
//  Estimates how often each pillbox fires.
//

import Foundation

/// Estimates the fire interval of each pillbox from the changes of its armour
/// that the player sees.
///
/// A calm pillbox fires once each 100 ticks at a tank in its range. Each hit
/// on the pillbox halves the interval, down to 6 ticks, and the interval then
/// grows by 1 tick for each 32 ticks. So a pillbox that a tank hit a few times
/// stays dangerous for up to a minute. Call `update` once for each game state.
struct PillHeatTracker {
    /// The fire interval of a calm pillbox, in ticks.
    static let calmInterval: Float = 100
    /// The shortest fire interval, in ticks.
    static let hottestInterval: Float = 6
    /// The number of ticks for each tick that the interval grows.
    static let coolingTicks: Float = 32

    /// The estimated interval of each pillbox that a tank hit, by number.
    private var intervals: [Int: Float] = [:]
    /// The armour of each pillbox when the player last saw it, by number.
    private var armour: [Int: Int] = [:]
    private var lastTick: Int32?

    /// Updates the estimates for the time since the last update and for the
    /// armour changes of the pillboxes that the map shows.
    mutating func update(pills: [PillInfo], tick: Int32) {
        if let last = lastTick, tick > last {
            let cooling = Float(tick - last) / Self.coolingTicks
            for (number, interval) in intervals {
                let cooled = interval + cooling
                intervals[number] = cooled >= Self.calmInterval ? nil : cooled
            }
        }
        lastTick = tick
        for pill in pills {
            if let old = armour[pill.number], pill.armorLevel < old {
                var interval = intervals[pill.number] ?? Self.calmInterval
                for _ in 0..<(old - pill.armorLevel) {
                    interval = max(interval / 2, Self.hottestInterval)
                }
                intervals[pill.number] = interval
            }
            armour[pill.number] = pill.armorLevel
        }
    }

    /// Returns the estimated fire interval of the pillbox `number`, in ticks.
    func fireInterval(of number: Int) -> Float {
        return intervals[number] ?? Self.calmInterval
    }

    /// Returns the numbers of the pillboxes whose estimated fire interval is
    /// shorter than `interval` ticks.
    func pills(firingFasterThan interval: Float) -> Set<Int> {
        return Set(intervals.filter { $0.value < interval }.keys)
    }
}
