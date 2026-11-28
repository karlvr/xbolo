//
//  BaseStocks.swift
//  Standard Autopilot
//
//  Remembers the stocks of the friendly bases and works out what a base can
//  give to a tank.
//

import Foundation
import BoloKit

/// An amount of each of the three stocks of a base: armour, shells and mines.
/// It describes the stocks of a base, what a tank lacks, or what a base gives
/// to a tank.
struct StockAmounts: Equatable {
    var armour: Float = 0
    var shells: Float = 0
    var mines: Float = 0

    /// The most that a base keeps of one stock.
    static let maxStock: Float = 90
    /// The stocks of a base that was neutral when its new owner took it.
    static let full = StockAmounts(armour: maxStock, shells: maxStock, mines: maxStock)
    /// The armour that a base keeps back: a base gives armour only above this
    /// level.
    static let reservedArmour: Float = 5
    /// The armour that a base gives to a tank at one time.
    static let armourStep: Float = 5
    /// The ticks that a base needs to give one `armourStep` of armour.
    static let armourStepTicks: Float = 50
    /// The ticks that a base needs to give one shell or one mine.
    static let unitTicks: Float = 8

    /// True when every amount is less than 1.
    var isEmpty: Bool {
        return armour < 1 && shells < 1 && mines < 1
    }

    /// The ticks that a base needs to give these amounts to a tank on it: the
    /// armour first, then the shells, then the mines.
    var refuelTicks: Float {
        return (armour / Self.armourStep).rounded(.up) * Self.armourStepTicks
            + (shells.rounded(.down) + mines.rounded(.down)) * Self.unitTicks
    }

    /// Returns the stocks after `units` more of each, up to `maxStock`.
    func refilled(by units: Float) -> StockAmounts {
        return StockAmounts(armour: min(Self.maxStock, armour + units),
                            shells: min(Self.maxStock, shells + units),
                            mines: min(Self.maxStock, mines + units))
    }

    /// Returns what a base with these stocks gives to a tank that lacks
    /// `needs`, in whole units. A base gives no armour at the reserve level
    /// or below.
    func given(to needs: StockAmounts) -> StockAmounts {
        return StockAmounts(armour: min(needs.armour, max(0, armour - Self.reservedArmour)).rounded(.down),
                            shells: min(needs.shells, shells).rounded(.down),
                            mines: min(needs.mines, mines).rounded(.down))
    }
}

/// The stocks of each friendly base, as the player last saw them, and an
/// estimate of the stocks now.
///
/// The game shows the stocks of only the nearest friendly base within 8
/// tiles. This type remembers them with the tick of the sighting. The
/// estimate for a later tick is the sighting plus the refill since then: each
/// connected player adds 1 armour, 1 shell and 1 mine to every base each 1000
/// ticks, up to 90. It does not know of drain that the player does not see,
/// such as the refuelling of an ally or the shells of an enemy.
///
/// Call `update` once for each game state, before any query. A base that
/// changes owner loses its record. A base that the player captures gets the
/// stocks that the game gives it: full from a neutral base, empty from a
/// hostile base.
struct FriendlyBaseStocks {

    /// The stocks of one base at one tick.
    private struct Record {
        var stocks: StockAmounts
        var tick: Int32
    }

    /// The records, by base number.
    private var records: [Int: Record] = [:]
    /// The owner and the friendly flag of each base at the last update.
    private var lastOwners: [Int: (owner: Int, friendly: Bool)] = [:]
    /// The number of connected players at the last update.
    private var players = 1

    /// Records one game state.
    mutating func update(from gameState: GSRobotGameState) {
        let tick = gameState.tick
        let playerList = UnsafeBufferPointer(start: gameState.players, count: Int(gameState.playerscount))
        players = max(1, playerList.filter { $0.connected }.count)
        let bases = UnsafeBufferPointer(start: gameState.bases, count: Int(gameState.basescount))
        for (number, base) in bases.enumerated() where base.x >= 0 {
            let owner = (owner: Int(base.owner), friendly: base.friendly)
            defer { lastOwners[number] = owner }
            guard base.friendly else {
                records[number] = nil
                continue
            }
            if let before = lastOwners[number], !before.friendly || before.owner != owner.owner {
                let fromNeutral = before.owner < 0
                records[number] = Record(stocks: fromNeutral ? .full : StockAmounts(), tick: tick)
            }
        }
        let nearest = Int(gameState.nearestbase)
        if nearest >= 0, lastOwners[nearest]?.friendly == true {
            records[nearest] = Record(
                stocks: StockAmounts(armour: Float(gameState.nearestbasearmour),
                                     shells: Float(gameState.nearestbaseshells),
                                     mines: Float(gameState.nearestbasemines)),
                tick: tick)
        }
    }

    /// Returns the estimated stocks of the friendly base `number` at `tick`,
    /// or nil when the player has not seen its stocks since it became
    /// friendly.
    func estimate(of number: Int, at tick: Int32) -> StockAmounts? {
        guard let record = records[number] else { return nil }
        let elapsed = Float(max(0, tick &- record.tick))
        return record.stocks.refilled(by: Float(players) * elapsed / Self.replenishTicks)
    }

    /// The number of ticks in which each player adds 1 to each stock of a
    /// base.
    private static let replenishTicks: Float = 1000
}
