//
//  BaseCollectorBrain+Trees.swift
//  Standard Autopilot
//
//  Gets trees for the goals that need them, and keeps the stock that the
//  brain needs now.
//

import Foundation
import BoloKit

/// A trip to forest to get trees for a goal: the forest tile, the stock at
/// which the trip ends and what the brain does after it.
struct TreeTrip {
    /// The forest tile that the builder takes trees from now.
    var forest: TilePos
    /// The trees at which the trip ends.
    let wantedTrees: Int32
    /// The trees that the goal needs. The brain gives the goal a pause after
    /// a trip that ended with fewer.
    let neededTrees: Int32
    /// The step count at which the trip started.
    let startTick: Int
    /// True when the brain goes back to the attack on a pillbox after the
    /// trip, and false when it chooses its goal again.
    let resumesPillAttack: Bool
}

extension BaseCollectorBrain {

    // MARK: - Tree budget

    /// The trees that the brain keeps for roads and repairs, besides the
    /// trees that its goals need now. A road takes 2 trees, and a repair
    /// about 1 tree for each 4 armour.
    var treeReserve: Int32 { 20 }
    /// The steps for which a need for a boat counts in the budget after the
    /// brain last found it: 1 minute.
    var boatNeedSteps: Int { 3000 }

    /// True when the brain needs a boat for a goal and the tank has none.
    var needsBoatTrees: Bool {
        return tickCount < boatNeededUntil && !world.hasBoat
    }

    /// The trees that the tank should have now: 4 for each carried pillbox,
    /// 2 for each wall that the next pillbox take needs, 20 when a goal needs
    /// a boat, and `treeReserve` for roads and repairs, at most a full stock
    /// of 40. The brain gets trees until the tank has them, and it does not
    /// cut more, because trees grow back slowly.
    var treeBudget: Int32 {
        let pills = stocks.pills * pillTrees
        let walls = pillAttackNeedsWalls ? Int32(wallTakeWalls) * wallTrees : 0
        let boat = needsBoatTrees ? boatTrees : 0
        return min(Int32(kMaxTrees), pills + walls + boat + treeReserve)
    }

    /// True when the attack on a pillbox in progress has not planned its
    /// walls yet, and will plan them.
    private var pillAttackNeedsWalls: Bool {
        guard state == .attackingPill, let attack = pillAttack else { return false }
        return !attack.wallsPlanned && attack.spot == nil
    }

    /// The distance in tiles within which a trip for trees looks for forest.
    var treeTripReach: Int { 20 }
    /// The highest path cost of a trip to a forest tile.
    var treeTripMaxCost: Float { 50 }
    /// The distance from the forest tile at which the tank stops, so that
    /// the builder has a short walk.
    var treeTripStopDistance: Float { 1.8 }
    /// The steps after which a trip for trees ends: 40 seconds.
    var treeTripTimeout: Int { 2000 }
    /// The steps after which the brain tries a trip again, when a trip ended
    /// before the tank had the trees that its goal needs: 30 seconds.
    var treeTripRetrySteps: Int { 1500 }
    /// The number of forest tiles that the brain plans a path to when a trip
    /// starts.
    var treeTripCandidates: Int { 3 }
    /// The distance in tiles from a forest tile within which a path costs
    /// less, while the tank has fewer trees than `treeBudget`. The
    /// builder reaches forest within `passingTreeReach`.
    var treeDetourRadius: Int { 2 }
    /// The steps for which the brain keeps the map of tiles near forest.
    var treeDetourMapSteps: Int { 250 }

    /// Returns true when the paths of the current state may lead past
    /// forest: the tank has fewer trees than `treeBudget`, the game has
    /// no opponents, and the state is not a race for a base, a retreat, an
    /// escape or a fight. In a game with opponents, duels showed that the
    /// detours cost more than the trees give.
    var routesPastTrees: Bool {
        guard stocks.trees < treeBudget, !world.hasOpponents else { return false }
        switch state {
        case .exploring:
            return true
        case .attackingPill:
            return !(pillAttack?.underFire ?? false)
        case .navigatingToBase:
            return targetBase?.ownership == .hostile
        case .scanning, .attackingBase, .retreatingToRefuel, .refueling, .escaping, .fightingTank, .buildingBoat,
             .angeringPill, .fetchingBuilder, .gettingTrees:
            return false
        }
    }

    /// Sets the pathfinder to prefer tiles near forest while
    /// `routesPastTrees` is true, and to treat all tiles alike otherwise.
    func updateTreeDetour() {
        guard routesPastTrees else {
            pathfinder.discountedTiles = nil
            return
        }
        if nearForest == nil || tickCount - nearForestTick >= treeDetourMapSteps {
            nearForest = world.nearForestMap(radius: treeDetourRadius)
            nearForestTick = tickCount
        }
        pathfinder.discountedTiles = nearForest
    }

    // MARK: - Trips for trees

    /// Starts a trip for trees when `pillAttack` needs walls or a blocker
    /// pillbox that the tank cannot pay for. Returns true when the trip
    /// started.
    func startTreeTripForTake(gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        let needed = gameState.tankpillcount > 0 ? pillTrees : Int32(2 * wallTakeWalls)
        guard gameState.tanktrees < needed else { return false }
        return startTreeTrip(needed: needed, resumesPillAttack: true, gameState: gameState, tankTile: tankTile)
    }

    /// Starts a trip for trees when the tank carries pillboxes that the
    /// builder can put down, and has fewer trees than they cost. Returns true
    /// when the trip started. In quick expansion, the pillbox that the tank
    /// keeps to block shells does not count.
    func startTreeTripForPills(gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        let spare = gameState.tankpillcount - (posture.keepsBlocker ? 1 : 0)
        let needed = min(Int32(kMaxTrees), gameState.tankpillcount * pillTrees)
        guard spare > 0, gameState.tanktrees < needed, !world.friendlyBases.isEmpty else { return false }
        return startTreeTrip(needed: needed, resumesPillAttack: false, gameState: gameState, tankTile: tankTile)
    }

    /// Starts a trip for trees when the tank has fewer than `treeBudget`
    /// and has nothing else to do. Returns true when the trip started. In a
    /// game with opponents, a tank that waits stays near its base, so no
    /// trip starts.
    func startTreeTripForStock(gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        guard gameState.tanktrees < treeBudget, gameState.tankshells > Int32(kLowShellsThreshold),
              !world.hasOpponents else { return false }
        return startTreeTrip(needed: treeBudget, resumesPillAttack: false, gameState: gameState, tankTile: tankTile)
    }

    /// Starts a trip to the nearest safe forest that the tank reaches, to
    /// get at least `needed` trees, and at least `treeBudget`: the
    /// tank is there already. Returns true when the trip started. It does
    /// not start while the builder is out, in the range of a hostile
    /// pillbox, or soon after a trip that failed.
    func startTreeTrip(needed: Int32, resumesPillAttack: Bool, gameState: GSRobotGameState,
                       tankTile: TilePos) -> Bool {
        guard tickCount >= treeTripBlockedUntil, gameState.builderstate == 1, gameState.tankhasboat == 0,
              world.pillsThreatening(tankTile).isEmpty else { return false }
        let candidates = world.forestTiles(near: tankTile, within: treeTripReach)
            .filter { !failedRoads.contains($0) && builderIsSafe(at: $0, from: $0.vec2f) }
            .prefix(treeTripCandidates)
        for forest in candidates {
            guard planPathToTarget(from: tankTile, to: forest), let path = currentPath,
                  path.totalCost <= treeTripMaxCost else { continue }
            NSLog("[Brain] Going for trees at (%d, %d), has %d, needs %d", forest.x, forest.y, gameState.tanktrees, needed)
            treeTrip = TreeTrip(forest: forest, wantedTrees: min(Int32(kMaxTrees), max(needed, treeBudget)),
                                neededTrees: needed, startTick: tickCount, resumesPillAttack: resumesPillAttack)
            state = .gettingTrees
            return true
        }
        currentPath = nil
        treeTripBlockedUntil = tickCount + treeTripRetrySteps
        return false
    }

    /// Drives to forest, stops next to it and sends the builder for trees
    /// until the tank has the trees that the trip wants.
    func handleGettingTrees(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard var trip = treeTrip else {
            state = .scanning
            return
        }
        guard gameState.tanktrees < trip.wantedTrees, tickCount - trip.startTick <= treeTripTimeout,
              gameState.builderstate != 0, world.pillsThreatening(tankTile).isEmpty else {
            finishTreeTrip(gameState: gameState)
            return
        }
        if world.tile(at: trip.forest) != .forestTile || failedRoads.contains(trip.forest)
            || !builderIsSafe(at: trip.forest, from: trip.forest.vec2f) {
            // The builder took the trees of this tile, or cannot take them.
            guard let next = world.forestTiles(near: tankTile, within: treeTripReach)
                .first(where: { !failedRoads.contains($0) && builderIsSafe(at: $0, from: $0.vec2f) }) else {
                finishTreeTrip(gameState: gameState)
                return
            }
            trip.forest = next
            treeTrip = trip
            currentPath = nil
            replanCounter = replanInterval
        }
        if distance(trip.forest.vec2f, gameState.tankposition) <= treeTripStopDistance {
            cmd.decelerate = true
            if gameState.builderstate == 1, world.builderCanWalk(from: gameState.tankposition, to: trip.forest) {
                builderJob = .road(tile: trip.forest, before: world.tile(at: trip.forest))
                cmd.buildercommand = .BUILDERTREE
                cmd.builderx = Int32(trip.forest.x)
                cmd.buildery = Int32(trip.forest.y)
            } else if gameState.builderstate == 1 {
                failedRoads.insert(trip.forest)
            }
            return
        }
        if replanCounter >= replanInterval || currentPath == nil {
            if !planPathToTarget(from: tankTile, to: trip.forest) {
                failedRoads.insert(trip.forest)
                return
            }
        }
        if let path = currentPath, !path.isEmpty {
            applySteeringToCmd(steering.followPath(path, gameState: gameState), cmd: cmd)
        } else {
            cmd.decelerate = true
        }
    }

    /// Ends the trip for trees. The brain goes back to the pillbox attack
    /// that the trip served, or chooses its goal again.
    private func finishTreeTrip(gameState: GSRobotGameState) {
        guard let trip = treeTrip else { return }
        NSLog("[Brain] Trees: %d after the trip for %d", gameState.tanktrees, trip.neededTrees)
        if gameState.tanktrees < trip.neededTrees {
            treeTripBlockedUntil = tickCount + treeTripRetrySteps
        }
        treeTrip = nil
        currentPath = nil
        replanCounter = replanInterval
        state = trip.resumesPillAttack && pillAttack != nil ? .attackingPill : .scanning
    }
}
