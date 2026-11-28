//
//  BaseCollectorBrain+Refuel.swift
//  Standard Autopilot
//
//  Chooses the base to refuel on by its stocks and its distance, and decides
//  when to leave a base that has nothing more to give.
//

import Foundation
import BoloKit

/// What the tank does on a friendly base that it refuels on.
enum RefuelDecision {
    /// Stay: the base still gives, or the tank has no better choice.
    case stay
    /// Leave for the next goal: the tank has enough and the base has nothing
    /// more to give.
    case goOn
    /// Leave for another friendly base that serves the tank better.
    case moveTo(BaseInfo)
}

extension BaseCollectorBrain {

    /// The stocks that the brain assumes for a friendly base whose stocks it
    /// never saw.
    var unseenBaseStocks: StockAmounts {
        return StockAmounts(armour: 30, shells: 30, mines: 30)
    }

    /// The cost in ticks that a better base must save before a tank on its
    /// way, or on a drained base, changes its base.
    var refuelSwitchMargin: Float { 150 }

    /// A friendly base with its refuel cost.
    struct RankedBase {
        let base: BaseInfo
        /// The refuel cost in ticks (see `RefuelPlanner`).
        let cost: Float
    }

    /// Returns the planner for the stocks of the tank now.
    func refuelPlanner() -> RefuelPlanner {
        return RefuelPlanner(
            tank: StockAmounts(armour: Float(stocks.armour), shells: Float(stocks.shells), mines: Float(stocks.mines)),
            retreatArmour: Float(world.risk.retreatArmour))
    }

    /// Returns the estimated stocks of `base` at `tick`.
    func stocksOf(_ base: BaseInfo, at tick: Int32) -> StockAmounts {
        return friendlyStocks.estimate(of: base.number, at: tick) ?? unseenBaseStocks
    }

    /// Returns the safe friendly bases, the cheapest first. The cost of a
    /// base is the drive from `tankTile`, the time that the base needs to
    /// give what the tank lacks, and a charge for what the base cannot give.
    /// The stocks of a base are the estimate for the tick of arrival. A base
    /// that a friendly pillbox fires along costs the extra distance of
    /// `fireLineBaseDetour`. Bases whose numbers are in `excluding` do not
    /// count.
    func rankedRefuelBases(near tankTile: TilePos, excluding: Set<Int> = []) -> [RankedBase] {
        let planner = refuelPlanner()
        return world.refuelCandidates(excluding: excluding).map { candidate in
            let tiles = candidate.base.pos.floatDistance(to: tankTile)
                + (candidate.onFireLine ? WorldModel.fireLineBaseDetour : 0)
            let arrival = gameTick &+ Int32(tiles * RefuelPlanner.ticksPerTile)
            let cost = planner.cost(tilesAway: tiles, stocks: stocksOf(candidate.base, at: arrival))
                + enemyDetourTiles(to: candidate.base.pos, from: tankTile) * RefuelPlanner.ticksPerTile
            return RankedBase(base: candidate.base, cost: cost)
        }.sorted { $0.cost < $1.cost }
    }

    /// The distance in tiles from a straight drive to a base within which an
    /// enemy tank makes the drive dangerous.
    var enemyDriveDistance: Float { 7 }
    /// The distance in tiles from a base within which an enemy tank makes the
    /// refuel dangerous.
    var enemyBaseDistance: Float { 9 }
    /// The distance from the tank within which the brain counts an enemy tank
    /// for the choice of a base.
    var enemyBaseChoiceDistance: Float { 25 }

    /// Returns the cost in tiles that the enemy tanks in sight add to a drive
    /// from `tankTile` to `base`. For each enemy tank, the cost is 4 tiles for
    /// each tile by which it stands within `enemyDriveDistance` of the drive,
    /// and 3 tiles for each tile by which it stands within `enemyBaseDistance`
    /// of the base, times the caution that the enemy earns (`avoidanceWeight`):
    /// an opponent that is alone and hits as seldom as a robot adds nothing. A
    /// tank that drives past an enemy tank, or to a base next to one, takes
    /// hits.
    func enemyDetourTiles(to base: TilePos, from tankTile: TilePos) -> Float {
        let from = tankTile.vec2f
        let to = base.vec2f
        let segment = Vec2f(x: to.x - from.x, y: to.y - from.y)
        let lengthSquared = max(segment.x * segment.x + segment.y * segment.y, 0.01)
        var total: Float = 0
        for enemy in world.enemyTanks where distance(enemy.position, from) <= enemyBaseChoiceDistance {
            let t = min(max(((enemy.position.x - from.x) * segment.x + (enemy.position.y - from.y) * segment.y) / lengthSquared, 0), 1)
            let closest = Vec2f(x: from.x + segment.x * t, y: from.y + segment.y * t)
            let cost = 4 * max(0, enemyDriveDistance - distance(enemy.position, closest))
                + 3 * max(0, enemyBaseDistance - distance(enemy.position, to))
            total += cost * avoidanceWeight(of: enemy.player)
        }
        return total
    }

    /// Returns the estimated shells that the safe friendly base with the
    /// lowest refuel cost can give, or 0 when the tank has no such base.
    func shellsAvailable(near tankTile: TilePos) -> Float {
        guard let best = rankedRefuelBases(near: tankTile).first else { return 0 }
        return stocksOf(best.base, at: gameTick).shells
    }

    /// Returns what the tank does on the friendly base `base`, where it
    /// stands. The tank stays while the base gives it something. When the base
    /// has nothing more to give, the tank goes on if it has enough for its
    /// next goal, else it goes to another base when that serves it better,
    /// else it stays: a tank that is too weak to act has nowhere better.
    func decision(onBase base: BaseInfo, tankTile: TilePos) -> RefuelDecision {
        let planner = refuelPlanner()
        let needs = planner.needs
        let here = stocksOf(base, at: gameTick)
        if !here.given(to: needs).isEmpty || needs.isEmpty {
            return .stay
        }
        if planner.canGoOn {
            return .goOn
        }
        let hereCost = planner.cost(tilesAway: 0, stocks: here)
        if let best = rankedRefuelBases(near: tankTile, excluding: [base.number]).first,
           best.cost + refuelSwitchMargin < hereCost {
            return .moveTo(best.base)
        }
        return .stay
    }

    /// Returns a base that is better than `base` for a tank on its way to
    /// `base`, or nil. A base is better when its refuel cost is lower by
    /// `refuelSwitchMargin`. The tank learns the stocks of a base when it
    /// comes within 8 tiles, so a base that the tank passes can turn out to
    /// have more or less than the estimate.
    func betterBase(than base: BaseInfo, near tankTile: TilePos) -> BaseInfo? {
        let ranking = rankedRefuelBases(near: tankTile)
        guard let current = ranking.first(where: { $0.base.number == base.number }),
              let best = ranking.first, best.base.number != base.number,
              best.cost + refuelSwitchMargin < current.cost else { return nil }
        return best.base
    }

    /// Writes a line to the log that gives the stocks of `base` that the
    /// brain assumes.
    func logRefuelChoice(_ reason: String, base: BaseInfo) {
        let stocks = stocksOf(base, at: gameTick)
        NSLog("[Brain] %@ the base at (%d, %d): about %.0f armour, %.0f shells, %.0f mines; the tank has %d armour, %d shells",
              reason, base.pos.x, base.pos.y, stocks.armour, stocks.shells, stocks.mines, self.stocks.armour, self.stocks.shells)
    }
}
