//
//  RefuelPlanner.swift
//  Standard Autopilot
//
//  Ranks friendly bases for refuelling by what they can give and how far they
//  are.
//

import Foundation

/// Judges the bases that a tank can refuel on. It compares what a base can
/// give to a tank with what the tank lacks, and sets that against the time to
/// drive there.
///
/// Make one planner for a tank state. `cost(tilesAway:stocks:)` gives the
/// cost of a base in ticks: the lower, the better. A drained base is cheap to
/// reach and quick to use, but it leaves the tank short, so a shortfall
/// carries a cost that is higher than the time that the base saves.
/// `canGoOn` is true when the tank does not need a base for its next goal.
struct RefuelPlanner {

    /// The stocks that the tank carries.
    let tank: StockAmounts
    /// The armour at which the tank retreats to refuel.
    let retreatArmour: Float

    /// The armour at which a tank counts as full.
    static let fullArmour: Float = 38
    /// The number of shells at which a tank counts as full.
    static let fullShells: Float = 38
    /// The number of mines at which a tank counts as full.
    static let fullMines: Float = 20
    /// The ticks that a tank needs for one tile on average.
    static let ticksPerTile: Float = 21
    /// The number of shells with which a tank can act on its next goal.
    static let goOnShells: Float = 10
    /// The armour above the retreat armour with which a tank can act on its
    /// next goal.
    static let goOnArmourMargin: Float = 15
    /// The cost in ticks of 1 armour that the base cannot give.
    static let missedArmourTicks: Float = 20
    /// The cost in ticks of 1 shell that the base cannot give.
    static let missedShellTicks: Float = 15
    /// The cost in ticks of 1 mine that the base cannot give.
    static let missedMineTicks: Float = 4
    /// The cost in ticks of 1 armour that the tank still lacks for its next
    /// goal after the refuel.
    static let weakArmourTicks: Float = 60
    /// The cost in ticks of 1 shell that the tank still lacks for its next
    /// goal after the refuel.
    static let weakShellTicks: Float = 60

    /// What the tank lacks to count as full.
    var needs: StockAmounts {
        return StockAmounts(armour: max(0, Self.fullArmour - tank.armour),
                            shells: max(0, Self.fullShells - tank.shells),
                            mines: max(0, Self.fullMines - tank.mines))
    }

    /// True when the tank has the armour and the shells for its next goal, so
    /// that it can leave a base that has nothing more to give.
    var canGoOn: Bool {
        return tank.armour >= retreatArmour + Self.goOnArmourMargin && tank.shells >= Self.goOnShells
    }

    /// Returns the cost in ticks of refuelling on a base `tilesAway` tiles
    /// away, with `stocks` at the time of arrival. The cost is the drive, the
    /// time that the base needs to give what it can, and a charge for what it
    /// cannot give and for the weakness that is left.
    func cost(tilesAway: Float, stocks: StockAmounts) -> Float {
        let needs = self.needs
        let given = stocks.given(to: needs)
        var cost = tilesAway * Self.ticksPerTile + given.refuelTicks
        cost += (needs.armour - given.armour) * Self.missedArmourTicks
        cost += (needs.shells - given.shells) * Self.missedShellTicks
        cost += (needs.mines - given.mines) * Self.missedMineTicks
        let goOnArmour = retreatArmour + Self.goOnArmourMargin
        cost += max(0, goOnArmour - (tank.armour + given.armour)) * Self.weakArmourTicks
        cost += max(0, Self.goOnShells - (tank.shells + given.shells)) * Self.weakShellTicks
        return cost
    }
}
