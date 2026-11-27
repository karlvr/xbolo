//
//  BaseCollectorBrain.swift
//  XBolo
//
//  A brain that navigates the map collecting bases. Attacks hostile bases
//  and retreats to friendly bases to refuel when low on resources.
//

import Foundation
import BoloKit

// MARK: - Exploration Chunk

/// A coarse grid position for tracking explored areas.
struct ChunkPos: Hashable {
    let cx: Int
    let cy: Int
}

// MARK: - Brain State Machine

enum BrainState {
    case scanning              // Looking for a target base
    case navigatingToBase      // Driving toward a target base
    case attackingBase         // Shooting at a hostile base
    case retreatingToRefuel   // Heading back to a friendly base
    case refueling            // Sitting on a friendly base restocking
    case exploring             // No known targets — exploring unexplored map areas
    case escaping              // Nothing to do — leaving the range of hostile pillboxes
    case attackingPill         // Shooting a pillbox to armour 0, then picking it up
    case fightingTank          // Shooting an enemy tank that is near
}

/// An attack on one pillbox: the pillbox, the tile to shoot it from, and the
/// phase of the attack.
struct PillAttack {
    enum Phase {
        /// The tank drives to `spot`.
        case approaching
        /// The tank stands in range and fires.
        case firing
        /// The tank stopped firing and stands still until hits push it out
        /// of the pillbox's range. This costs less armour than a turn away
        /// under fire.
        case ceasing(Cease)
    }
    /// The progress of the tank out of range after it stopped firing.
    struct Cease {
        /// The tick and the distance from the pillbox when the tank stopped.
        let startTick: Int32
        let startDistance: Float
        /// The tick of the last hit on the tank, and its armour after it.
        var lastHitTick: Int32
        var armour: Int32

        init(tick: Int32, distance: Float, armour: Int32) {
            startTick = tick
            startDistance = distance
            lastHitTick = tick
            self.armour = armour
        }
    }
    /// The number of the pillbox.
    let pill: Int
    /// The tile that the tank drives to, to shoot the pillbox.
    var spot: TilePos?
    var phase = Phase.approaching
    /// True while the tank stands in the pillbox's fire.
    var underFire: Bool {
        if case .approaching = phase { return false }
        return true
    }
}

// MARK: - Base Collector Brain

public class BaseCollectorBrain: NSObject, GSRobotProtocol {

    // Components
    private let world = WorldModel()
    private var pathfinder: Pathfinder!
    private let steering = SteeringController()
    private let aiming = AimingController()
    private let dodger = ShellDodger()

    // State
    private var state: BrainState = .scanning {
        didSet {
            if state != oldValue {
                NSLog("[Brain] %@ → %@", "\(oldValue)", "\(state)")
            }
        }
    }
    private var targetBase: BaseInfo?
    private var currentPath: PathResult? {
        didSet { pathVersion += 1 }
    }
    /// The number of the current path. It changes each time the path changes.
    private var pathVersion = 0
    /// The waypoints of the current path for `debugInfo`, made once per path.
    private var debugPath: (version: Int, waypoints: [[Int]])?
    private var refuelBase: BaseInfo?
    private var tickCount = 0
    private var replanCounter = 0
    private var pathFailCount = 0
    private var lastTankTile = TilePos(x: -1, y: -1)
    private var progress = ProgressTracker()
    /// True when the tank was alive on the previous step.
    private var wasAlive = false
    private var lastHadBoat = false
    private var unreachableTargets: [TilePos: Int] = [:]  // pos -> tick when it was blacklisted

    // Exploration state — track which map chunks we've visited
    private var exploredChunks = Set<ChunkPos>()
    private var exploreTarget: TilePos?
    private var exploreFailCount = 0
    /// The tick at which the brain had explored every chunk, or nil while
    /// there is more to explore.
    private var explorationExhaustedTick: Int?
    /// The tick count after which the brain explores again after it explored
    /// every chunk (about one minute).
    private let reexploreInterval = 3000
    /// The tile that the brain drives to while it escapes pillbox range.
    private var escapeTarget: TilePos?
    /// The pillbox attack in progress, if any.
    private var pillAttack: PillAttack?
    /// The estimated fire interval of each pillbox.
    private var pillHeat = PillHeatTracker()
    /// The shells of the tank on this step.
    private var tankShells: Int32 = 0
    /// The armour in each friendly base when the player last saw its
    /// stocks, by base number. The status panel shows the stocks of the
    /// nearest friendly base. A base refills slowly, so an empty base stays
    /// nearly empty for a long time.
    private var baseArmour: [Int: Int32] = [:]
    /// The armour below which a base counts as empty.
    private let emptyBaseArmour: Int32 = 5


    // How often to recalculate path (ticks)
    private let replanInterval = 50  // Once per second
    private let maxPathFailures = 3  // Give up on target after this many failures
    private let unreachableCooldown = 500  // Re-try unreachable targets after ~10 seconds
    private let chunkSize = 16  // Exploration chunk size in tiles
    private let maxExploreFailures = 3  // Give up on an explore target after this many failures

    public override required init() {
        super.init()
        pathfinder = Pathfinder(world: world)
        steering.world = world
    }

    public static var minimumRobotInterfaceVersionRequired: Int32 {
        return GS_ROBOT_CURRENT_INTERFACE_VERSION
    }

    public func stepXBoloRobot(with gameState: GSRobotGameState) -> GSRobotCommandState {
        let cmd = GSRobotCommandState()
        tickCount += 1

        // Skip brain execution while the tank is dead. Running the state
        // machine during death corrupts state (shouldRetreat fires because
        // armor is 0, pathfinding fails from invalid position, etc.).
        // Reset state so we start clean on respawn.
        // A tank with 0 armour is still alive: the next hit kills it. So use
        // tankalive, not the armour.
        if !gameState.tankalive {
            if wasAlive {
                // Just died — reset everything for respawn
                NSLog("[Brain] Tank died — resetting state")
                world.deathSpots = Array((world.deathSpots + [lastTankTile]).suffix(maxDeathSpots))
                resetBrainState()
            }
            wasAlive = false
            return cmd
        }
        if !wasAlive {
            // The tank spawned here, at the start or after a death.
            spawnPoints.insert(tilePosFromVec2f(gameState.tankposition))
        }
        wasAlive = true

        replanCounter += 1
        tankShells = gameState.tankshells
        if gameState.nearestbase >= 0 {
            baseArmour[Int(gameState.nearestbase)] = gameState.nearestbasearmour
        }

        // Update world model
        world.update(from: gameState)
        pillHeat.update(pills: world.pills, tick: gameState.tick)
        world.hotPills = pillHeat.pills(firingFasterThan: hotPillInterval)

        // Boat status changed — water costs flip, so force a replan
        let currentHasBoat = gameState.tankhasboat != 0
        if currentHasBoat != lastHadBoat {
            NSLog("[Brain] Boat status changed: %@", currentHasBoat ? "got boat" : "lost boat")
            currentPath = nil
            replanCounter = replanInterval  // Force immediate replan
        }
        lastHadBoat = currentHasBoat

        let tankTile = tilePosFromVec2f(gameState.tankposition)

        // Mark all chunks within the tank's visibility range (14 tiles) as explored.
        // This means the tank doesn't need to travel to the center of each chunk —
        // simply being able to see into it is enough.
        markVisibleChunksExplored(tankTile: tankTile)

        // Detect respawn: tank teleported far away (spawned at a new location).
        let teleported = lastTankTile.x >= 0
            && (abs(tankTile.x - lastTankTile.x) > 5 || abs(tankTile.y - lastTankTile.y) > 5)
        if teleported {
            NSLog("[Brain] Respawn detected at (%d, %d)", tankTile.x, tankTile.y)
            resetBrainState()
        }
        // Detect being stuck: if the tank drives but makes no progress,
        // abandon the current target.
        let stuck = progress.update(position: gameState.tankposition,
                                    tick: gameState.tick,
                                    tryingToMove: isMovingState,
                                    obstructed: gameState.tankobstructed)
        if stuck && state != .scanning {
            NSLog("[Brain] Stuck at (%d, %d)%@ — abandoning current goal",
                  tankTile.x, tankTile.y, gameState.tankobstructed ? " against terrain" : "")
            if state == .attackingPill {
                if let attack = pillAttack, let pill = world.pill(number: attack.pill) {
                    unreachableTargets[pill.pos] = tickCount
                }
                pillAttack = nil
            } else if let target = targetBase {
                unreachableTargets[target.pos] = tickCount
            }
            if let target = exploreTarget {
                exploredChunks.insert(chunkFor(target))
                exploreTarget = nil
            }
            progress.reset()
            currentPath = nil
            state = .scanning
        }

        lastTankTile = tankTile

        // Check for critical situations that override current state. Under a
        // pillbox's fire, the attack ends the fight itself: a turn away costs
        // more armour.
        let underPillFire = state == .attackingPill && (pillAttack?.underFire ?? false)
        if shouldRetreat(gameState: gameState) && state != .retreatingToRefuel && state != .refueling && !underPillFire {
            transitionToRetreat(tankTile: tankTile)
        }

        // In a boat, one hit sinks the boat and the tank drowns. A calm
        // pillbox fires once in 2 seconds, so a boat can pass it. A hot
        // pillbox fires many times a second, so a tank in a boat in its range
        // leaves the range first.
        let hotPillFires = world.pillsThreatening(tankTile).contains {
            pillHeat.fireInterval(of: $0.number) < PillHeatTracker.calmInterval
        }
        if gameState.tankhasboat != 0 && state != .escaping && hotPillFires,
           let safe = world.nearestSafeTile(from: tankTile) {
            NSLog("[Brain] In a boat in the range of a hot pillbox — escaping")
            escapeTarget = safe
            planPathToTarget(from: tankTile, to: safe)
            state = .escaping
        }

        considerFight(gameState: gameState)

        // Run state machine
        switch state {
        case .scanning:
            handleScanning(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .navigatingToBase:
            handleNavigating(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .attackingBase:
            handleAttacking(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .retreatingToRefuel:
            handleRetreating(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .refueling:
            handleRefueling(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .exploring:
            handleExploring(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .escaping:
            handleEscaping(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .attackingPill:
            handleAttackingPill(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .fightingTank:
            handleFightingTank(cmd: cmd, gameState: gameState, tankTile: tankTile)
        }

        // Fire at an enemy tank in the line of fire, in any state.
        fireAtEnemyInLine(cmd: cmd, gameState: gameState)

        useBuilder(cmd: cmd, gameState: gameState, tankTile: tankTile)

        // With no goal, stop: the tank keeps its speed until it brakes, and
        // it can coast into the sea.
        if goalTile == nil && !cmd.accelerate && !cmd.decelerate {
            cmd.decelerate = true
        }

        // Change speed when a shell will hit the tank. Under a pillbox's fire
        // the tank faces the pillbox, and a change of speed does not help.
        if !(state == .attackingPill && (pillAttack?.underFire ?? false)) {
            applyShellDodging(cmd: cmd, gameState: gameState)
        }

//        NSLog("[Cmd] accel=%d decel=%d left=%d right=%d",
//              cmd.accelerate ? 1 : 0, cmd.decelerate ? 1 : 0,
//              cmd.left ? 1 : 0, cmd.right ? 1 : 0)

        return cmd
    }

    // MARK: - Debug Info

    /// Returns the state, the goal tile and the planned path of the brain.
    public func debugInfo() -> [String: Any]? {
        var info: [String: Any] = ["state": "\(state)", "pathVersion": pathVersion]
        if let goal = goalTile {
            info["target"] = [goal.x, goal.y]
        }
        if let path = currentPath {
            if debugPath?.version != pathVersion {
                debugPath = (pathVersion, path.waypoints.map { [$0.x, $0.y] })
            }
            info["path"] = debugPath?.waypoints
        }
        return info
    }

    /// True when the brain tries to drive somewhere in its current state. It
    /// is false while the tank waits on purpose, for example on a base to
    /// refuel or in range of a base that it attacks.
    private var isMovingState: Bool {
        switch state {
        case .navigatingToBase, .retreatingToRefuel, .exploring, .escaping:
            return true
        case .attackingPill:
            return !(pillAttack?.underFire ?? false)
        case .scanning, .attackingBase, .refueling, .fightingTank:
            return false
        }
    }

    /// The tile that the brain drives to in its current state, if any.
    private var goalTile: TilePos? {
        switch state {
        case .navigatingToBase, .attackingBase:
            return targetBase?.pos
        case .retreatingToRefuel, .refueling:
            return refuelBase?.pos
        case .exploring:
            return exploreTarget
        case .escaping:
            return escapeTarget
        case .attackingPill:
            guard let attack = pillAttack, let pill = world.pill(number: attack.pill) else { return nil }
            return pill.armorLevel == 0 || attack.underFire ? pill.pos : attack.spot
        case .fightingTank:
            return fightTarget.map { tilePosFromVec2f($0.position) }
        case .scanning:
            return nil
        }
    }

    // MARK: - State Handlers

    private func handleScanning(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        // Don't stand still while deciding — if we're in danger, keep moving.
        // If we're on a friendly base, decelerate (refuel while thinking).
        let onFriendlyBase = world.base(at: tankTile)?.ownership == .friendly
        let inDanger = !world.pillsThreatening(tankTile).isEmpty

        if onFriendlyBase {
            cmd.decelerate = true  // Park on base to refuel
        } else if inDanger {
            cmd.accelerate = true  // Keep moving — don't be a sitting duck
        }

        // Look for the best target base
        if let target = pickTargetBase(tankTile: tankTile) {
            targetBase = target
            NSLog("[Brain] Target: %@ base at (%d, %d)", "\(target.ownership)", target.pos.x, target.pos.y)
            planPathToTarget(from: tankTile, to: target.pos, breakWalls: true)
            state = .navigatingToBase
        } else if let pill = pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: false) {
            // A dead pillbox only needs the tank to drive over it.
            startPillAttack(pill)
        } else if world.unseenTargets > 0
                    && !(explorationExhaustedTick.map({ tickCount - $0 < reexploreInterval }) ?? false) {
            // Explore the map to find the bases and pillboxes that the player
            // has not seen, before the long fights with live pillboxes.
            explorationExhaustedTick = nil
            transitionToExploring(tankTile: tankTile)
        } else if let pill = pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true) {
            startPillAttack(pill)
        } else {
            // Nothing to capture and nothing left to explore: park safely.
            park(cmd: cmd, gameState: gameState, tankTile: tankTile)
        }
    }

    private func startPillAttack(_ pill: PillInfo) {
        NSLog("[Brain] Target: pillbox %d at (%d, %d), armour %d", pill.number, pill.pos.x, pill.pos.y, pill.armorLevel)
        pillAttack = PillAttack(pill: pill.number)
        currentPath = nil
        replanCounter = replanInterval
        state = .attackingPill
    }

    /// Waits safely when the brain has nothing to do: it refuels on a friendly
    /// base that no pillbox covers, or leaves pillbox range, or stops.
    private func park(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        if let base = refuelBaseCandidate(near: tankTile) {
            refuelBase = base
            if tankTile == base.pos {
                // Already parked on the base, which refuels the tank. Stay in
                // this state, so that the brain sees a new target at once.
                cmd.decelerate = true
            } else {
                state = .retreatingToRefuel
                replanCounter = replanInterval
            }
        } else if !world.pillsThreatening(tankTile).isEmpty, let safe = world.nearestSafeTile(from: tankTile) {
            escapeTarget = safe
            planPathToTarget(from: tankTile, to: safe)
            state = .escaping
        } else {
            cmd.decelerate = true
        }
    }

    private func handleEscaping(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let target = escapeTarget, !world.pillsThreatening(tankTile).isEmpty else {
            escapeTarget = nil
            state = .scanning
            cmd.decelerate = true
            return
        }
        if replanCounter >= replanInterval {
            planPathToTarget(from: tankTile, to: target)
        }
        if let path = currentPath, !path.isEmpty {
            applySteeringToCmd(steering.followPath(path, gameState: gameState), cmd: cmd)
        } else {
            cmd.decelerate = true
        }
    }

    private func handleNavigating(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let target = targetBase else {
            state = .scanning
            return
        }

        // Check if target base ownership changed (someone else captured it)
        if world.base(at: target.pos)?.ownership == .friendly {
            // Already ours! Pick a new target.
            state = .scanning
            return
        }

        // Check if we've arrived at the target.
        // Use tile adjacency (Manhattan distance) not Euclidean distance,
        // because Euclidean < 2.0 can mean "close but with a wall between us".
        let distToTarget = distance(gameState.tankposition, target.pos.vec2f)
        let tileAdjacent = tankTile.distance(to: target.pos) <= 1

        if tileAdjacent {
            // Check if the base has been captured (turned friendly)
            if world.base(at: target.pos)?.ownership == .friendly {
                state = .scanning
                return
            }

            if target.ownership == .hostile {
                state = .attackingBase
                return
            } else {
                // Neutral base — drive directly onto it to capture.
                // Stay here until it turns friendly.
                let steer = steering.steerToward(target: target.pos.vec2f, gameState: gameState, stopAtTarget: true)
                applySteeringToCmd(steer, cmd: cmd)
                return
            }
        }

        // Replan periodically and re-evaluate whether this is still the best target.
        // Only replan on the timer — do NOT replan every tick when currentPath is nil,
        // as that runs expensive A* pathfinding 50 times per second.
        if replanCounter >= replanInterval {
            // Re-evaluate: pickTargetBase already returns the best target
            // (nearest neutral first, then nearest hostile). If it differs
            // from our current target, switch — don't cling to a stale goal
            // when a better one is available.
            if let better = pickTargetBase(tankTile: tankTile), better.pos != target.pos {
                targetBase = better
                planPathToTarget(from: tankTile, to: better.pos, breakWalls: true)
                return
            }

            if !planPathToTarget(from: tankTile, to: target.pos, breakWalls: true) {
                pathFailCount += 1
            }
        }

        // Follow the path
        if let path = currentPath, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, gameState: gameState)
        } else {
            // No path found — stop and wait for the next scheduled replan.
            cmd.decelerate = true
            if pathFailCount >= maxPathFailures {
                // Can't reach this target — blacklist it temporarily and pick a new one
                if let target = targetBase {
                    NSLog("[Brain] Blacklisting unreachable base at (%d, %d)", target.pos.x, target.pos.y)
                    unreachableTargets[target.pos] = tickCount
                }
                pathFailCount = 0
                state = .scanning
            }
        }
    }

    private func handleAttacking(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let target = targetBase else {
            state = .scanning
            return
        }

        // Check if base is now captured
        let ownership = world.base(at: target.pos)?.ownership
        if ownership == .friendly || ownership == .neutral {
            // Base is no longer hostile - drive onto it to claim
            if ownership == .neutral {
                let steer = steering.steerToward(target: target.pos.vec2f, gameState: gameState, stopAtTarget: true)
                applySteeringToCmd(steer, cmd: cmd)
            } else {
                state = .scanning
            }
            return
        }

        let distToTarget = distance(gameState.tankposition, target.pos.vec2f)

        // Stop within firing range. A tank cannot drive backwards, so a tank
        // nearer than that stays and fires: a hostile base stops the shell
        // even when the tank is next to it.
        let idealRange: Float = 4.0
        if distToTarget > idealRange + 1.5 {
            // Too far, move closer
            let steer = steering.steerToward(target: target.pos.vec2f, gameState: gameState)
            applySteeringToCmd(steer, cmd: cmd)
        } else {
            // Good range - turn the gun to the target and hold position.
            // Turn to within half the hit tolerance, so that a small overshoot
            // still lets the aiming controller fire.
            let desiredAngle = angleTo(from: gameState.tankposition, to: target.pos.vec2f)
            let diff = normalizeAngle(desiredAngle - gameState.tankangle)

            let turnThreshold = aiming.hitTolerance(distance: distToTarget) / 2
            if diff > turnThreshold {
                cmd.left = true
            } else if diff < -turnThreshold {
                cmd.right = true
            }

            // Slight brake to hold position
            cmd.decelerate = true
        }

        // Aim and fire at the base. A hostile base with armour stops shells.
        let aimResult = aiming.aimAtSolid(tile: target.pos, gameState: gameState)
        cmd.gunup = aimResult.gunup
        cmd.gundown = aimResult.gundown
        cmd.fire = aimResult.fire

        // Check if we need to retreat for ammo
        if gameState.tankshells <= Int32(kLowShellsThreshold) {
            transitionToRetreat(tankTile: tankTile)
        }
    }

    private func handleRetreating(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let base = refuelBase else {
            // No friendly base known - scan for one
            if let fb = refuelBaseCandidate(near: tankTile) {
                refuelBase = fb
            } else {
                // No friendly base at all - just keep fighting
                state = .scanning
                return
            }
            return
        }

        let distToBase = distance(gameState.tankposition, base.pos.vec2f)

        // Check if we've arrived
        // A base refuels a tank on its tile.
        if tankTile == base.pos && gameState.tankspeed < 1.0 {
            state = .refueling
            return
        }

        // Near the base, brake in time to stop on it: a tank that slides
        // past a base on the coast drowns.
        if distToBase <= stoppingDistance(speed: gameState.tankspeed) + 2.0
            && world.shellPathIsClear(from: gameState.tankposition, to: base.pos) {
            let steer = steering.steerToward(target: base.pos.vec2f, gameState: gameState, stopAtTarget: true)
            applySteeringToCmd(steer, cmd: cmd)
            return
        }

        // Replan periodically (not every tick — A* is expensive)
        if replanCounter >= replanInterval {
            planPathToTarget(from: tankTile, to: base.pos)
        }

        // Follow path to friendly base
        if let path = currentPath, !path.isEmpty {
            let steer = steering.followPath(path, gameState: gameState)
            applySteeringToCmd(steer, cmd: cmd)
        } else {
            // No path to friendly base — stop and wait for the next scheduled replan
            cmd.decelerate = true
        }
    }

    private func handleRefueling(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        // Stay on the base - brake
        cmd.decelerate = true

        // Make sure we're on the base tile: a base refuels a tank on its
        // tile only.
        if let base = refuelBase {
            if tankTile != base.pos {
                // Drifted off the base, steer back
                cmd.decelerate = false
                let steer = steering.steerToward(target: base.pos.vec2f, gameState: gameState, stopAtTarget: true)
                applySteeringToCmd(steer, cmd: cmd)
                return
            }

            // Check if base is still friendly
            if world.base(at: base.pos)?.ownership != .friendly {
                // Base was captured from us!
                state = .scanning
                return
            }

            // When this base has no armour left, refuel on another one.
            if emptyBases.contains(base.number) && gameState.tankarmor < Int32(kMaxArmor - 2),
               let other = world.nearestSafeFriendlyBase(to: tankTile, excluding: emptyBases) {
                NSLog("[Brain] Base at (%d, %d) is empty — refuelling at (%d, %d)",
                      base.pos.x, base.pos.y, other.pos.x, other.pos.y)
                refuelBase = other
                currentPath = nil
                replanCounter = replanInterval
                state = .retreatingToRefuel
                return
            }
        }

        // Wait until fully restocked — especially armor, since we
        // retreated because we were damaged. Don't leave early.
        let fullyStocked = gameState.tankshells >= Int32(kMaxShells - 2)
            && gameState.tankarmor >= Int32(kMaxArmor - 2)
            && gameState.tankmines >= Int32(kMaxMines / 2)

        if fullyStocked {
            state = .scanning
        }
    }

    private func handleExploring(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        // Check if a base target has appeared while exploring
        if let target = pickTargetBase(tankTile: tankTile) {
            targetBase = target
            planPathToTarget(from: tankTile, to: target.pos, breakWalls: true)
            state = .navigatingToBase
            return
        }

        // Check if we can already see the explore target chunk (no need to walk right up to it)
        if let target = exploreTarget {
            let targetChunk = chunkFor(target)
            if exploredChunks.contains(targetChunk) {
                // We can see it from here — pick a new target
                exploreTarget = nil
                exploreFailCount = 0
            }
        }

        if exploreTarget == nil {
            if let target = pickExploreTarget(tankTile: tankTile) {
                exploreTarget = target
                exploreFailCount = 0
                NSLog("[Brain] Explore target: (%d, %d), %d/%d chunks explored",
                      target.x, target.y, exploredChunks.count,
                      (kWorldWidth / chunkSize) * (kWorldHeight / chunkSize))
                if !planPathToTarget(from: tankTile, to: target, breakWalls: true, allowBoats: exploreByBoat) {
                    // Can't reach this target — mark chunk as explored and try another
                    exploredChunks.insert(chunkFor(target))
                    exploreTarget = nil
                    return
                }
            } else {
                // Everywhere is explored or unreachable. Wait a while before
                // the brain explores again.
                NSLog("[Brain] All chunks explored — resetting exploration")
                exploredChunks.removeAll()
                explorationExhaustedTick = tickCount
                exploreByBoat = true
                state = .scanning
                return
            }
        }

        // Replan periodically
        if replanCounter >= replanInterval, let target = exploreTarget {
            // Also re-check for bases each replan
            if let base = pickTargetBase(tankTile: tankTile) {
                targetBase = base
                planPathToTarget(from: tankTile, to: base.pos, breakWalls: true)
                state = .navigatingToBase
                return
            }
            if !planPathToTarget(from: tankTile, to: target, breakWalls: true, allowBoats: exploreByBoat) {
                exploreFailCount += 1
            }
        }

        // Follow the path
        if let path = currentPath, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, gameState: gameState)
        } else {
            // Can't reach explore target — wait for replan. exploreFailCount
            // is incremented in planPathToTarget when pathfinding fails.
            cmd.decelerate = true
            if exploreFailCount >= maxExploreFailures {
                // Mark this chunk as explored (even though we couldn't reach it)
                // so we don't keep trying
                if let target = exploreTarget {
                    exploredChunks.insert(chunkFor(target))
                }
                exploreTarget = nil
                exploreFailCount = 0
            }
        }
    }

    // MARK: - Exploration

    /// The tank's visibility radius in tiles (the game uses a 29x29 rect = 14 tiles each side).
    private let visibilityRange = 14

    /// Mark all chunks that fall within the tank's visibility as explored.
    private func markVisibleChunksExplored(tankTile: TilePos) {
        let minCX = max(0, (tankTile.x - visibilityRange) / chunkSize)
        let maxCX = min(kWorldWidth / chunkSize - 1, (tankTile.x + visibilityRange) / chunkSize)
        let minCY = max(0, (tankTile.y - visibilityRange) / chunkSize)
        let maxCY = min(kWorldHeight / chunkSize - 1, (tankTile.y + visibilityRange) / chunkSize)

        for cy in minCY...maxCY {
            for cx in minCX...maxCX {
                exploredChunks.insert(ChunkPos(cx: cx, cy: cy))
            }
        }
    }

    private func chunkFor(_ pos: TilePos) -> ChunkPos {
        return ChunkPos(cx: pos.x / chunkSize, cy: pos.y / chunkSize)
    }

    /// Get a passable land tile within the chunk to navigate to: bases and
    /// pillboxes are on land, and the tank sees the sea from the coast.
    /// Tries the center first, then searches nearby within the chunk.
    private func passableTileInChunk(_ chunk: ChunkPos) -> TilePos? {
        let baseX = chunk.cx * chunkSize
        let baseY = chunk.cy * chunkSize
        let center = TilePos(x: baseX + chunkSize / 2, y: baseY + chunkSize / 2)
        func isLand(_ pos: TilePos) -> Bool {
            return world.movementCost(at: pos, inBoat: false) != nil && !world.isWaterTile(at: pos)
                && world.tile(at: pos) != .unknownTile
        }

        // Try center first
        if isLand(center) {
            return center
        }

        // Search outward from center within the chunk for a passable tile
        for radius in 1..<(chunkSize / 2) {
            for dx in -radius...radius {
                for dy in -radius...radius {
                    if abs(dx) != radius && abs(dy) != radius { continue }
                    let pos = TilePos(x: center.x + dx, y: center.y + dy)
                    guard pos.x >= baseX, pos.x < baseX + chunkSize,
                          pos.y >= baseY, pos.y < baseY + chunkSize else { continue }
                    if isLand(pos) {
                        return pos
                    }
                }
            }
        }

        // No known land: an unknown tile, which may be land.
        for dy in 0..<chunkSize {
            for dx in 0..<chunkSize {
                let pos = TilePos(x: baseX + dx, y: baseY + dy)
                if world.tile(at: pos) == .unknownTile {
                    return pos
                }
            }
        }
        return nil // Entire chunk is impassable (e.g., ocean)
    }

    /// True when exploration may take a boat: after a round of exploration
    /// on foot found nothing more to explore, for other islands. Without
    /// this, a tank that boards a boat explores the open sea along the coast.
    private var exploreByBoat = false

    private func transitionToExploring(tankTile: TilePos) {
        state = .exploring
        exploreTarget = nil
        exploreFailCount = 0
        currentPath = nil
    }

    /// Check whether a chunk is adjacent to (or contains) any known land tiles.
    /// Chunks that are entirely deep sea with no land neighbors are deprioritized
    /// since bolo maps have a central landmass surrounded by ocean.
    private func chunkNearLand(_ chunk: ChunkPos) -> Bool {
        // Check this chunk and its 8 neighbors for any non-sea, non-unknown tiles
        for dcy in -1...1 {
            for dcx in -1...1 {
                let cx = chunk.cx + dcx
                let cy = chunk.cy + dcy
                guard cx >= 0, cx < kWorldWidth / chunkSize,
                      cy >= 0, cy < kWorldHeight / chunkSize else { continue }

                let baseX = cx * chunkSize
                let baseY = cy * chunkSize
                // Sample a few positions in the chunk
                for sy in stride(from: 0, to: chunkSize, by: 4) {
                    for sx in stride(from: 0, to: chunkSize, by: 4) {
                        let t = world.tile(at: TilePos(x: baseX + sx, y: baseY + sy))
                        if t != .seaTile && t != .minedSeaTile && t != .unknownTile {
                            return true
                        }
                    }
                }
            }
        }
        return false
    }

    /// Pick the nearest unexplored chunk to navigate toward. Chunks with
    /// known land, or next to it, come first. Open sea comes last.
    private func pickExploreTarget(tankTile: TilePos) -> TilePos? {
        let chunksX = kWorldWidth / chunkSize
        let chunksY = kWorldHeight / chunkSize
        let tankChunk = chunkFor(tankTile)

        // The best target and its distance in each tier: land or near land
        // (0), and open sea (2).
        var best: [(target: TilePos, dist: Float)?] = [nil, nil, nil]

        // Search in expanding rings from the tank's chunk
        let maxRadius = max(chunksX, chunksY)
        for radius in 1...maxRadius {
            for dcx in -radius...radius {
                for dcy in -radius...radius {
                    // Only check the border of this ring
                    if abs(dcx) != radius && abs(dcy) != radius { continue }

                    let cx = tankChunk.cx + dcx
                    let cy = tankChunk.cy + dcy
                    guard cx >= 0, cx < chunksX, cy >= 0, cy < chunksY else { continue }

                    let chunk = ChunkPos(cx: cx, cy: cy)
                    if exploredChunks.contains(chunk) { continue }

                    // Find a passable tile in this chunk; skip if entirely impassable
                    guard let target = passableTileInChunk(chunk) else {
                        exploredChunks.insert(chunk) // Mark impassable chunks as explored
                        continue
                    }
                    let dist = target.floatDistance(to: tankTile)
                    let tier = world.tile(at: target) != .unknownTile || chunkNearLand(chunk) ? 0 : 2
                    if dist < best[tier]?.dist ?? .infinity {
                        best[tier] = (target, dist)
                    }
                }
            }
            // The nearest ring with a target of the first tier wins.
            if let land = best[0] { return land.target }
        }
        return best[1]?.target ?? best[2]?.target
    }

    // MARK: - Tank Fights

    /// The distance within which the brain fights an enemy tank.
    private let fightEngageDistance: Float = 6.5
    /// The distance beyond which the brain stops a fight.
    private let fightDisengageDistance: Float = 9.0
    /// The armour that the tank needs to start a fight.
    private let fightMinArmour: Int32 = 20
    /// The distance that the tank keeps from the enemy in a fight.
    private let fightRange: (min: Float, max: Float) = (3.5, 5.5)

    /// The enemy tank that the brain fights now.
    private var fightTarget: EnemyTank? {
        guard state == .fightingTank, let player = fightPlayer else { return nil }
        return world.enemyTanks.first { $0.player == player }
    }
    /// The number of the player whose tank the brain fights.
    private var fightPlayer: Int?
    /// The last tick at which the brain had a clear shot at its fight
    /// target.
    private var fightClearTick: Int32 = 0
    /// The tick before which the brain does not start a new fight.
    private var fightCooldownUntil: Int32 = 0
    /// The ticks without a clear shot after which the brain stops a fight,
    /// and the ticks before it starts the next one.
    private let fightBlockedTicks: Int32 = 100
    private let fightCooldownTicks: Int32 = 250

    /// Returns true when the tank can shoot `enemy` now: the line of fire is
    /// clear, and the enemy is not on a base, which would stop the shells.
    private func hasClearShot(at enemy: EnemyTank, gameState: GSRobotGameState) -> Bool {
        let enemyTile = tilePosFromVec2f(enemy.position)
        return world.base(at: enemyTile) == nil
            && world.shellPathIsClear(from: gameState.tankposition, to: enemyTile)
    }

    /// Starts a fight when an enemy tank is near and the tank is fit to
    /// fight. A tank that retreats, escapes or stands under a pillbox's fire
    /// goes on with that, and a tank in a boat does not fight.
    private func considerFight(gameState: GSRobotGameState) {
        switch state {
        case .retreatingToRefuel, .escaping, .fightingTank:
            return
        case .attackingPill where pillAttack?.underFire ?? false:
            return
        default:
            break
        }
        guard gameState.tankarmor >= fightMinArmour, gameState.tankshells > Int32(kLowShellsThreshold),
              gameState.tankhasboat == 0, gameState.tick >= fightCooldownUntil else { return }
        let near = world.enemyTanks
            .map { (tank: $0, dist: distance(gameState.tankposition, $0.position)) }
            .filter { $0.dist <= fightEngageDistance && hasClearShot(at: $0.tank, gameState: gameState) }
            .min { $0.dist < $1.dist }
        guard let enemy = near else { return }
        NSLog("[Brain] Fighting the tank of player %d", enemy.tank.player)
        fightPlayer = enemy.tank.player
        fightClearTick = gameState.tick
        currentPath = nil
        state = .fightingTank
    }

    /// Turns the gun to where a shell meets the enemy tank and fires, and
    /// keeps the tank between 3.5 and 5.5 tiles from it.
    private func handleFightingTank(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        if let enemy = fightTarget, hasClearShot(at: enemy, gameState: gameState) {
            fightClearTick = gameState.tick
        }
        guard let enemy = fightTarget,
              distance(gameState.tankposition, enemy.position) <= fightDisengageDistance,
              gameState.tick - fightClearTick < fightBlockedTicks,
              gameState.tankshells > Int32(kLowShellsThreshold) else {
            fightPlayer = nil
            fightCooldownUntil = gameState.tick + fightCooldownTicks
            state = .scanning
            return
        }
        let dist = distance(gameState.tankposition, enemy.position)
        let solution = aiming.lead(from: gameState.tankposition, target: enemy.position, velocity: enemy.velocity)
        // Keep the gun range a little past the point where the shell meets
        // the enemy.
        let wantedRange = min(kMaxRange, (solution?.distance ?? dist) + 0.5)
        if gameState.gunrange < wantedRange - 0.25 {
            cmd.gunup = true
        } else if gameState.gunrange > wantedRange + 0.75 {
            cmd.gundown = true
        }
        let aimAngle = solution?.angle ?? angleTo(from: gameState.tankposition, to: enemy.position)
        let diff = normalizeAngle(aimAngle - gameState.tankangle)
        let tolerance = solution.map { aiming.tankHitTolerance($0) } ?? 0.1
        if diff > tolerance / 2 {
            cmd.left = true
        } else if diff < -tolerance / 2 {
            cmd.right = true
        }
        if dist > fightRange.max && abs(diff) < .pi / 4 {
            cmd.accelerate = true
        } else if dist < fightRange.min || gameState.tankspeed > 1.5 {
            cmd.decelerate = true
        }
        fireAtEnemyInLine(cmd: cmd, gameState: gameState)
    }

    /// Fires when a shell from the gun as it points now meets an enemy tank,
    /// and sets the gun range for the nearest enemy in reach.
    private func fireAtEnemyInLine(cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        guard !cmd.fire, gameState.gunready, gameState.tankhasboat == 0 else { return }
        for enemy in world.enemyTanks {
            guard let solution = aiming.lead(from: gameState.tankposition, target: enemy.position, velocity: enemy.velocity),
                  solution.distance <= kMaxRange else { continue }
            let error = abs(normalizeAngle(solution.angle - gameState.tankangle))
            guard error < aiming.tankHitTolerance(solution) else { continue }
            let meet = Vec2f(x: gameState.tankposition.x + cosf(solution.angle) * solution.distance,
                             y: gameState.tankposition.y - sinf(solution.angle) * solution.distance)
            guard world.shellPathIsClear(from: gameState.tankposition, to: tilePosFromVec2f(meet)) else { continue }
            if gameState.gunrange >= solution.distance {
                cmd.fire = true
                return
            }
            if !cmd.gundown {
                cmd.gunup = true
            }
            return
        }
    }

    // MARK: - Pillbox Attack

    /// The distances from a pillbox of the tiles that the tank drives to, to
    /// shoot it. Near the edge of the pillbox's range of 8 tiles, a few hits
    /// push the tank out of range when the tank stops firing.
    private let pillSpotMinDistance: Float = 6.3
    private let pillSpotMaxDistance: Float = 7.0
    /// The distance from a pillbox within which the tank stops and fires,
    /// when its shells reach the pillbox.
    private let pillFiringDistance: Float = 7.0
    /// The least armour at which the tank stops firing. It stops earlier
    /// when it needs more hits to be pushed out of range, but not earlier
    /// than at `pillCeaseMaxArmour`.
    private let pillCeaseArmour = 15
    private let pillCeaseMaxArmour = 30
    /// The distance that one hit pushes the tank, about.
    private let pillHitPush: Float = 0.35
    /// The distance from a pillbox that its shells reach, with a margin.
    private let pillShellReach: Float = 8.6
    /// The longest flight of a pillbox shell, in ticks.
    private let pillShellFlightTicks: Int32 = 60
    /// The ticks after the tank stops firing within which hits must push the
    /// tank back. After that, the tank drives out of range.
    private let pillCeaseStuckTicks: Int32 = 30
    /// The deepest distance inside a pillbox's range from which the tank
    /// waits for hits to push it out. Each hit pushes the tank about 0.4
    /// tiles.
    private let pillCeaseMaxDepth: Float = 1.5
    /// The shortest estimated fire interval, in ticks, at which the brain
    /// starts an attack on a live pillbox. A hot pillbox hits the tank many
    /// times before the tank can fire, so the brain waits for it to cool. A
    /// cooler pillbox gives more hits for the armour of one sortie, so with
    /// few bases to refuel on, the brain waits longer.
    private let pillAttackMinInterval: Float = 60
    /// The shortest interval when the tank can refuel on 2 or more bases.
    private let pillAttackMinIntervalManyBases: Float = 30
    /// The shortest interval for a sortie that can kill the pillbox.
    private let pillFinishMinInterval: Float = 20
    /// The fire interval, in ticks, below which a pillbox counts as hot for
    /// the danger of paths.
    private let hotPillInterval: Float = 50
    /// The armour and shells that the tank needs to start an attack on a live
    /// pillbox. With less, the brain refuels first.
    private let pillAttackMinArmour = 35
    private let pillAttackMinShells = 20

    /// Shoots the target pillbox from a firing spot until its armour is 0,
    /// and then drives over it to pick it up. The retreat rule takes the tank
    /// to refuel when its armour is low, and the attack goes on after that.
    private func handleAttackingPill(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard var attack = pillAttack, let pill = world.pill(number: attack.pill), pill.ownership == .hostile else {
            // The pillbox is ours, or the map no longer shows it.
            pillAttack = nil
            state = .scanning
            return
        }
        defer { pillAttack = attack }

        if pill.armorLevel == 0 {
            // A dead pillbox: drive over it to pick it up.
            attack.phase = .approaching
            if tankTile.distance(to: pill.pos) <= 1 {
                applySteeringToCmd(steering.steerToward(target: pill.pos.vec2f, gameState: gameState), cmd: cmd)
                return
            }
            if replanCounter >= replanInterval || currentPath == nil {
                if !planPathToTarget(from: tankTile, to: pill.pos, breakWalls: true) {
                    abandonPillAttack(pill)
                    return
                }
            }
            if let path = currentPath, !path.isEmpty {
                followPathBreakingWalls(path, cmd: cmd, gameState: gameState)
            }
            return
        }

        let dist = distance(gameState.tankposition, pill.pos.vec2f)
        let otherPillFires = !world.pillsThreatening(tankTile).allSatisfy({ $0.number == pill.number })
        let inPillRange = dist <= WorldModel.pillRange + 0.2

        if case .ceasing(var cease) = attack.phase {
            // Stand still and let the hits push the tank out of range. The
            // shells in flight reach 8.5 tiles, so wait until the tank is out
            // of their reach too, or until they had time to land. Then the
            // brain refuels, and attacks again when the pillbox is cool.
            if gameState.tankarmor < cease.armour {
                cease.lastHitTick = gameState.tick
            }
            cease.armour = gameState.tankarmor
            attack.phase = .ceasing(cease)
            let quietTicks = gameState.tick - cease.lastHitTick
            let outOfRange = dist > WorldModel.pillRange
            if dist > pillShellReach || (outOfRange && quietTicks >= pillShellFlightTicks) || otherPillFires {
                NSLog("[Brain] Out of range of pillbox %d (armour %d)", pill.number, pill.armorLevel)
                attack.phase = .approaching
                state = .scanning
                return
            }
            // When something behind the tank stops the hits from pushing it,
            // or the hits stop before the tank is out of range, drive out of
            // range.
            let pushed = dist - cease.startDistance
            let stuck = gameState.tick - cease.startTick >= pillCeaseStuckTicks && pushed < 0.25
            if !outOfRange && (stuck || quietTicks >= 2 * pillShellFlightTicks),
               let safe = world.nearestSafeTile(from: tankTile) {
                NSLog("[Brain] Hits do not push the tank from pillbox %d — escaping", pill.number)
                attack.phase = .approaching
                escapeTarget = safe
                planPathToTarget(from: tankTile, to: safe)
                state = .escaping
                return
            }
            cmd.decelerate = true
            return
        }

        // A shell from a boat explodes on land, so the tank fires from land.
        let onLand = gameState.tankhasboat == 0 && !world.isWaterTile(at: tankTile)
        let canFire = onLand && !otherPillFires
            && aiming.canReach(tile: pill.pos, from: gameState.tankposition)
            && world.shellPathIsClear(from: gameState.tankposition, to: pill.pos)
        let firing: Bool
        if case .firing = attack.phase { firing = true } else { firing = false }
        if !firing && gameState.tankarmor <= Int32(pillAttackMinArmour) - 10 {
            // Hits on the way cost too much armour: refuel first.
            NSLog("[Brain] Armour too low to attack pillbox %d", pill.number)
            attack.phase = .approaching
            state = .scanning
            return
        }
        // Brake in time to stop near the edge of the gun's reach: each tile
        // deeper in the pillbox's range costs more hits on the way out.
        let stopping = stoppingDistance(speed: gameState.tankspeed)
        if canFire && (firing || dist - stopping <= pillFiringDistance) {
            // Stand, turn the gun to the pillbox and fire.
            attack.phase = .firing
            cmd.decelerate = true
            let diff = normalizeAngle(angleTo(from: gameState.tankposition, to: pill.pos.vec2f) - gameState.tankangle)
            let turnThreshold = aiming.hitTolerance(distance: dist) / 2
            if diff > turnThreshold {
                cmd.left = true
            } else if diff < -turnThreshold {
                cmd.right = true
            }
            let aim = aiming.aimAtSolid(tile: pill.pos, gameState: gameState)
            cmd.gunup = aim.gunup
            cmd.gundown = aim.gundown
            cmd.fire = aim.fire
            // Stop firing while the armour still covers the hits that push
            // the tank out of the reach of the pillbox's shells.
            // Deeper in the range, the tank drives out (see endPillSortie), so
            // it never keeps more than pillCeaseMaxArmour for the way out.
            let exitHits = Int32(max(0, ((pillShellReach - dist) / pillHitPush).rounded(.up)))
            let ceaseArmour = min(Int32(pillCeaseMaxArmour), max(Int32(pillCeaseArmour), 5 * exitHits + 5))
            if gameState.tankarmor <= ceaseArmour || gameState.tankshells <= Int32(kLowShellsThreshold) {
                endPillSortie(&attack, pill: pill, dist: dist, gameState: gameState, tankTile: tankTile)
            }
            return
        }
        if firing && inPillRange && onLand {
            // Hits pushed the tank out of its gun's reach. Driving back in
            // costs more armour than the hits are worth.
            endPillSortie(&attack, pill: pill, dist: dist, gameState: gameState, tankTile: tankTile)
            cmd.decelerate = true
            return
        }

        // Drive to a firing spot.
        attack.phase = .approaching
        if attack.spot == nil || replanCounter >= replanInterval || currentPath == nil {
            guard let spot = world.firingSpot(at: pill, near: tankTile,
                                              minDistance: pillSpotMinDistance, maxDistance: pillSpotMaxDistance),
                  planPathToTarget(from: tankTile, to: spot, breakWalls: true) else {
                abandonPillAttack(pill)
                return
            }
            attack.spot = spot
        }
        if let path = currentPath, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, gameState: gameState)
        } else {
            cmd.decelerate = true
        }
    }

    /// Ends the fire on `pill`. Near the edge of the pillbox's range, the tank
    /// stands still and a few hits push it out of range. Farther in, the hits
    /// cost too much, so the tank drives out of range.
    private func endPillSortie(_ attack: inout PillAttack, pill: PillInfo, dist: Float,
                               gameState: GSRobotGameState, tankTile: TilePos) {
        if WorldModel.pillRange - dist <= pillCeaseMaxDepth {
            attack.phase = .ceasing(PillAttack.Cease(tick: gameState.tick, distance: dist, armour: gameState.tankarmor))
        } else if let safe = world.nearestSafeTile(from: tankTile) {
            NSLog("[Brain] Too deep in the range of pillbox %d — escaping", pill.number)
            attack.phase = .approaching
            escapeTarget = safe
            planPathToTarget(from: tankTile, to: safe)
            state = .escaping
        } else {
            attack.phase = .ceasing(PillAttack.Cease(tick: gameState.tick, distance: dist, armour: gameState.tankarmor))
        }
    }

    /// Gives up the attack on `pill` for a while, because the tank cannot
    /// reach it or a tile to shoot it from.
    private func abandonPillAttack(_ pill: PillInfo) {
        NSLog("[Brain] Abandoning pillbox %d at (%d, %d)", pill.number, pill.pos.x, pill.pos.y)
        unreachableTargets[pill.pos] = tickCount
        pillAttack = nil
        currentPath = nil
        state = .scanning
    }

    /// Returns the hostile pillbox to attack, or nil when there is none to
    /// attack now. With `includeLive` false, only dead pillboxes count. A
    /// dead pillbox is the best target, because the tank only
    /// has to drive over it. A live pillbox needs a safe friendly base, where
    /// the tank refuels between attacks, and it must be cool enough. Each
    /// other pillbox that covers a pillbox makes it much harder, so it counts
    /// as 40 more tiles.
    private func pickTargetPill(tankTile: TilePos, gameState: GSRobotGameState, includeLive: Bool) -> PillInfo? {
        unreachableTargets = unreachableTargets.filter { tickCount - $0.value < unreachableCooldown }
        let hasRefuelBase = world.nearestSafeFriendlyBase(to: tankTile) != nil
        let readyToFight = gameState.tankarmor >= Int32(pillAttackMinArmour)
            && gameState.tankshells >= Int32(pillAttackMinShells)
        let refuelBases = world.friendlyBases.filter {
            !emptyBases.contains($0.number) && world.pillsThreatening($0.pos).isEmpty
        }.count
        let minInterval = refuelBases >= 2 ? pillAttackMinIntervalManyBases : pillAttackMinInterval
        let candidates = world.pills.filter { pill in
            guard pill.ownership == .hostile, unreachableTargets[pill.pos] == nil else { return false }
            if pill.armorLevel == 0 { return true }
            guard includeLive && hasRefuelBase && readyToFight,
                  !spawnPoints.contains(where: { $0.floatDistance(to: pill.pos) <= spawnSafetyDistance }) else { return false }
            let interval = pillHeat.fireInterval(of: pill.number)
            return interval >= minInterval
                || (interval >= pillFinishMinInterval && pill.armorLevel <= expectedSortieHits(interval: interval))
        }
        func cost(_ pill: PillInfo) -> Float {
            if pill.armorLevel == 0 {
                return pill.pos.floatDistance(to: tankTile)
            }
            let covering = world.pills.filter { other in
                other.number != pill.number && other.ownership == .hostile && other.armorLevel > 0
                    && other.pos.floatDistance(to: pill.pos) <= WorldModel.pillRange
            }.count
            return pill.pos.floatDistance(to: tankTile) + 2.0 * Float(pill.armorLevel) + 40.0 * Float(covering)
        }
        return candidates.min(by: { cost($0) < cost($1) })
    }

    /// Returns about how many hits a sortie lands on a pillbox whose fire
    /// interval is `interval` ticks at the start: about 8 on a calm pillbox,
    /// and fewer on a hot one, because each hit halves the interval.
    private func expectedSortieHits(interval: Float) -> Int {
        return Int(2 * log2(max(interval, PillHeatTracker.hottestInterval) / PillHeatTracker.hottestInterval))
    }

    // MARK: - State Reset

    private func resetBrainState() {
        state = .scanning
        targetBase = nil
        currentPath = nil
        refuelBase = nil
        replanCounter = 0
        pathFailCount = 0
        progress.reset()
        unreachableTargets.removeAll()
        exploreTarget = nil
        escapeTarget = nil
        pillAttack = nil
        fightPlayer = nil
        exploreFailCount = 0
        // Note: don't clear exploredChunks — we remember what we've seen across respawns
    }

    // MARK: - Decision Making

    /// Returns true when the tank needs to refuel and a friendly base exists
    /// to refuel on. Without such a base, the brain goes on and avoids danger.
    private func shouldRetreat(gameState: GSRobotGameState) -> Bool {
        let needsFuel = gameState.tankarmor <= Int32(kCriticalArmorThreshold)
            || (gameState.tankarmor <= Int32(kLowArmorThreshold) && gameState.tankshells <= Int32(kLowShellsThreshold))
        return needsFuel && world.nearestSafeFriendlyBase(to: tilePosFromVec2f(gameState.tankposition)) != nil
    }

    /// The numbers of the friendly bases that were nearly out of armour when
    /// the player last saw their stocks.
    private var emptyBases: Set<Int> {
        Set(baseArmour.filter { $0.value < emptyBaseArmour }.keys)
    }

    /// Returns the nearest safe friendly base to refuel on: one with armour
    /// if there is one, else the nearest safe friendly base.
    private func refuelBaseCandidate(near tankTile: TilePos) -> BaseInfo? {
        return world.nearestSafeFriendlyBase(to: tankTile, excluding: emptyBases)
            ?? world.nearestSafeFriendlyBase(to: tankTile)
    }

    private func transitionToRetreat(tankTile: TilePos) {
        state = .retreatingToRefuel
        refuelBase = refuelBaseCandidate(near: tankTile)
        currentPath = nil
        replanCounter = replanInterval // Force immediate replan
    }

    /// Pick the best target base to go after, skipping recently-unreachable targets.
    private func pickTargetBase(tankTile: TilePos) -> BaseInfo? {
        // Expire old blacklist entries
        unreachableTargets = unreachableTargets.filter { tickCount - $0.value < unreachableCooldown }

        func isReachable(_ base: BaseInfo) -> Bool {
            return unreachableTargets[base.pos] == nil
        }

        // Prefer neutral bases (easy capture) to hostile bases. Among them,
        // prefer near bases that no pillbox covers: each covering pillbox
        // counts as 40 more tiles, and more when the tank is damaged.
        func cost(_ base: BaseInfo) -> Float {
            return base.pos.floatDistance(to: tankTile)
                + 40.0 * world.armourFactor * Float(world.pillsThreatening(base.pos).count)
        }
        if let best = world.neutralBases.filter(isReachable).min(by: { cost($0) < cost($1) }) {
            return best
        }
        // A hit on a base heats the pillboxes of its owner near it, so attack
        // a hostile base only when no live hostile pillbox covers it. Take
        // those pillboxes first.
        // A hostile base takes shells, so without them the brain does other
        // things until it can refuel.
        if tankShells > Int32(kLowShellsThreshold),
           let best = world.hostileBases.filter({ isReachable($0) && world.pillsInRange($0.pos).isEmpty })
            .min(by: { cost($0) < cost($1) }) {
            return best
        }

        // All known bases are blacklisted or none exist — return nil
        // so the brain falls through to exploration mode
        return nil
    }

    // MARK: - Path Planning

    /// Plans the path to `to`. With `breakWalls`, the path can go through
    /// walls that the tank shoots on the way, when the tank has the shells.
    /// With `allowBoats` false, the path does not board a boat; a tank in a
    /// boat keeps it until it lands.
    @discardableResult
    private func planPathToTarget(from: TilePos, to: TilePos, breakWalls: Bool = false, allowBoats: Bool = true) -> Bool {
        replanCounter = 0
        currentPath = pathfinder.findPath(from: from, to: to, breakWalls: breakWalls && tankShells >= wallBreakMinShells,
                                          allowBoats: allowBoats)
        steering.resetPathProgress()
        if let path = currentPath {
            NSLog("[Brain] Path: (%d,%d)→(%d,%d), %d waypoints, cost %.1f",
                  from.x, from.y, to.x, to.y, path.waypoints.count, path.totalCost)
            return true
        } else {
            NSLog("[Brain] Path FAILED: (%d,%d)→(%d,%d)", from.x, from.y, to.x, to.y)
            return false
        }
    }

    // MARK: - Builder

    /// The friendly pillboxes that the builder puts around each base.
    private let pillsPerBase = 2
    /// The trees below which the builder gets more from forest nearby.
    private let treeReserve: Int32 = 20
    /// The trees for one pillbox.
    private let pillTrees: Int32 = 4
    /// The armour below which the builder repairs a friendly pillbox, and
    /// the distance from the base within which it does.
    private let pillRepairBelow = 12
    private let pillRepairDistance: Float = 6
    /// The last pillbox placement that the builder went out for, and the
    /// pillboxes that the tank carried then.
    private var lastPlacement: (spot: TilePos, pillCount: Int32)?
    /// The tiles where the builder could not put a pillbox down.
    private var failedPlacements: Set<TilePos> = []
    /// The tiles where the tank spawned. The game spawns the tank at the
    /// starts of the map, in a boat.
    private var spawnPoints: Set<TilePos> = []
    /// The number of recent places of death that the world model avoids.
    private let maxDeathSpots = 8
    /// The distance from a spawn point within which the brain does not
    /// attack a live pillbox. A tank that spawns in a boat in the range of a
    /// hot pillbox dies before it can leave the range.
    private let spawnSafetyDistance: Float = 9.0

    /// Uses the builder while the tank waits on a friendly base out of the
    /// range of hostile pillboxes. The builder puts carried pillboxes down
    /// around the base, where they defend it, repairs damaged friendly
    /// pillboxes near it, and gets trees from forest nearby when the tank has
    /// few.
    private func useBuilder(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard gameState.builderstate == 1 else { return }
        // The builder is back. When it took a pillbox out and still carries
        // it, the placement failed, so do not try that tile again.
        if let placement = lastPlacement {
            if gameState.tankpillcount >= placement.pillCount {
                failedPlacements.insert(placement.spot)
            }
            lastPlacement = nil
        }
        guard cmd.buildercommand == .BUILDERNILL,
              let base = world.base(at: tankTile), base.ownership == .friendly,
              world.pillsThreatening(tankTile).isEmpty else { return }
        if gameState.tankpillcount > 0 && gameState.tanktrees >= pillTrees,
           let spot = world.pillPlacementSpot(around: base, maxPills: pillsPerBase, excluding: failedPlacements) {
            NSLog("[Brain] Builder: pillbox at (%d, %d)", spot.x, spot.y)
            lastPlacement = (spot, gameState.tankpillcount)
            cmd.buildercommand = .BUILDERPILL
            cmd.builderx = Int32(spot.x)
            cmd.buildery = Int32(spot.y)
        } else if gameState.tanktrees > 0, let damaged = world.pills.first(where: { pill in
            pill.ownership == .friendly && pill.armorLevel < pillRepairBelow
                && pill.pos.floatDistance(to: base.pos) <= pillRepairDistance
                && world.builderCanWalk(from: gameState.tankposition, to: pill.pos)
        }) {
            // The builder repairs a damaged pillbox near the base, at about
            // 1 tree for each 4 armour.
            NSLog("[Brain] Builder: repair pillbox at (%d, %d)", damaged.pos.x, damaged.pos.y)
            cmd.buildercommand = .BUILDERPILL
            cmd.builderx = Int32(damaged.pos.x)
            cmd.buildery = Int32(damaged.pos.y)
        } else if gameState.tanktrees < treeReserve, let forest = world.nearestForest(to: tankTile, within: 5) {
            NSLog("[Brain] Builder: trees at (%d, %d)", forest.x, forest.y)
            cmd.buildercommand = .BUILDERTREE
            cmd.builderx = Int32(forest.x)
            cmd.buildery = Int32(forest.y)
        }
    }

    // MARK: - Walls

    /// The shells that the tank needs to plan a path through walls.
    private let wallBreakMinShells: Int32 = 10
    /// The distance from a wall on the path within which the tank stops and
    /// shoots it.
    private let wallShootDistance: Float = 3.0
    /// The distance along the path within which the brain looks for a wall.
    private let wallLookAhead: Float = 5.0

    /// Follows `path`. When a wall on the path is near, the tank stops and
    /// shoots it to rubble first.
    private func followPathBreakingWalls(_ path: PathResult, cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        if let wall = nextWall(on: path, gameState: gameState) {
            let dist = distance(gameState.tankposition, wall.vec2f)
            if dist <= wallShootDistance && gameState.tankhasboat == 0
                && world.shellPathIsClear(from: gameState.tankposition, to: wall) {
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
                return
            }
        }
        applySteeringToCmd(steering.followPath(path, gameState: gameState), cmd: cmd)
    }

    /// Returns the first wall on `path` that is within `wallLookAhead` tiles
    /// of the tank, or nil. Walls that the tank passed are rubble.
    private func nextWall(on path: PathResult, gameState: GSRobotGameState) -> TilePos? {
        for waypoint in path.waypoints where world.isWall(at: waypoint) {
            return distance(gameState.tankposition, waypoint.vec2f) <= wallLookAhead ? waypoint : nil
        }
        return nil
    }

    // MARK: - Shell Dodging

    /// Changes the speed when a shell will hit the tank, and keeps the turn
    /// commands of the steering.
    private func applyShellDodging(cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        let current: ShellDodger.SpeedChange
        if cmd.accelerate && !cmd.decelerate {
            current = .accelerate
        } else if cmd.decelerate && !cmd.accelerate {
            current = .brake
        } else {
            current = .keep
        }
        guard let change = dodger.dodge(gameState: gameState, current: current) else { return }
        cmd.accelerate = change == .accelerate
        cmd.decelerate = change == .brake
    }

    // MARK: - Helpers

    private func applySteeringToCmd(_ steer: SteeringOutput, cmd: GSRobotCommandState) {
        if steer.accelerate { cmd.accelerate = true }
        if steer.decelerate { cmd.decelerate = true }
        if steer.left { cmd.left = true }
        if steer.right { cmd.right = true }
    }
}
