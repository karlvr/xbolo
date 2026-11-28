//
//  HostileBaseArmour.swift
//  Standard Autopilot
//
//  Estimates the armour of hostile bases from what a player can see.
//

import Foundation
import BoloKit

/// Estimates the armour of each hostile base. The game does not show the
/// armour of a hostile base to a player, so the estimate comes from three
/// sources: the owner change of the base, the refill of all bases over time,
/// and the shells that the tank fires at the base.
///
/// Call `update` once for each game state, before any query. Read the
/// estimate with `armour(of:at:)`. A tank captures a hostile base by driving
/// onto its tile, and a base with `blockingArmour` or more stops the tank.
struct BaseArmourEstimates {

    /// The armour at which a hostile base stops a tank.
    static let blockingArmour: Float = 10
    /// The greatest armour of a base.
    static let maxArmour: Float = 90
    /// The armour that a shell takes from a base that has `hitDamage` armour
    /// or more.
    static let hitDamage: Float = 5
    /// The number of ticks in which each player adds 1 armour to each base.
    static let refillTicks: Float = 1000

    /// The estimate for one base.
    private struct Entry {
        /// The armour at `tick`.
        var armour: Float
        var tick: Int32
        /// The number of hits since the estimate last met the base, or since
        /// a tank failed to drive onto it.
        var hitsSinceTry = 0
    }

    /// The estimates, by base number. Only hostile bases have one.
    private var entries: [Int: Entry] = [:]
    /// The owner and the friendly flag of each base at the last update.
    private var lastOwners: [Int: (owner: Int, friendly: Bool)] = [:]
    /// The shells of the tank at the last update.
    private var lastTankShells: Int32 = 0
    /// The number of connected players at the last update. Each adds armour
    /// to every base.
    private var players = 1

    /// Records one game state: new hostile bases, the refill and the hits of
    /// the tank's shells.
    ///
    /// A hostile base that a player took from another player has 0 armour,
    /// and one that a player took from neutral has 90. A hostile base seen
    /// for the first time has an unknown armour, so the estimate is 90.
    /// - Parameters:
    ///   - gameState: The game state.
    ///   - firedAt: The number of the hostile base that the tank aimed its
    ///     gun at on the last step, or nil. A shell that the tank fires then
    ///     hits the base. A shell that the tank fires from next to the base
    ///     is gone before the next game state, so the tank counts its shots.
    mutating func update(from gameState: GSRobotGameState, firedAt: Int?) {
        let tick = gameState.tick
        let playerList = UnsafeBufferPointer(start: gameState.players, count: Int(gameState.playerscount))
        players = max(1, playerList.filter { $0.connected }.count)
        let bases = UnsafeBufferPointer(start: gameState.bases, count: Int(gameState.basescount))

        if let number = firedAt, lastTankShells > gameState.tankshells {
            hit(number, shots: Int(min(3, lastTankShells - gameState.tankshells)), at: tick)
        }
        lastTankShells = gameState.tankshells

        for (number, base) in bases.enumerated() where base.x >= 0 {
            let owner = (owner: Int(base.owner), friendly: base.friendly)
            defer { lastOwners[number] = owner }
            if base.friendly || base.owner < 0 {
                entries[number] = nil
            } else if let before = lastOwners[number] {
                if before.owner != owner.owner || before.friendly != owner.friendly {
                    let fromNeutral = before.owner < 0
                    entries[number] = Entry(armour: fromNeutral ? Self.maxArmour : 0, tick: tick)
                }
            } else {
                entries[number] = Entry(armour: Self.maxArmour, tick: tick)
            }
        }
    }

    /// Returns the estimated armour of the hostile base `number` at `tick`,
    /// or nil when the base is not hostile or the player has not seen it.
    func armour(of number: Int, at tick: Int32) -> Float? {
        return entries[number].map { refilled($0, at: tick) }
    }

    /// Returns the number of hits that the base took since a tank last
    /// failed to drive onto it, or 0 when the base has no estimate.
    func hitsSinceTry(of number: Int) -> Int {
        return entries[number]?.hitsSinceTry ?? 0
    }

    /// Records that a tank could not drive onto the hostile base `number`
    /// at `tick`. The base then has at least `blockingArmour`.
    mutating func noteBlocked(_ number: Int, at tick: Int32) {
        guard var entry = entries[number] else { return }
        entry.armour = max(refilled(entry, at: tick), Self.blockingArmour)
        entry.tick = tick
        entry.hitsSinceTry = 0
        entries[number] = entry
    }

    /// Takes the armour of `shots` hits from the base `number`. A shell takes
    /// armour only from a base that has `hitDamage` armour or more.
    private mutating func hit(_ number: Int, shots: Int, at tick: Int32) {
        guard var entry = entries[number] else { return }
        var armour = refilled(entry, at: tick)
        for _ in 0..<shots where armour >= Self.hitDamage {
            armour -= Self.hitDamage
            entry.hitsSinceTry += 1
        }
        entry.armour = armour
        entry.tick = tick
        entries[number] = entry
    }

    private func refilled(_ entry: Entry, at tick: Int32) -> Float {
        let elapsed = Float(max(0, tick &- entry.tick))
        return min(Self.maxArmour, entry.armour + Float(players) * elapsed / Self.refillTicks)
    }
}
