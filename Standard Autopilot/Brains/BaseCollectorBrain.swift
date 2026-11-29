//
//  BaseCollectorBrain.swift
//  Standard Autopilot
//
//  The state machine of the brain and its goals: bases, refuelling and
//  safety. The files BaseCollectorBrain+*.swift add exploration, pillbox
//  attacks, tank fights, the builder and walls.
//

import Foundation
import BoloKit

// MARK: - Exploration Chunk

/// A coarse grid position, for the places that the tank could not reach.
struct ChunkPos: Hashable {
    let cx: Int
    let cy: Int
}

// MARK: - Brain State Machine

/// The goal that the brain works on now.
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
    case buildingBoat          // Building a boat on a river, to reach other islands
    case angeringPill          // Shooting a friendly pillbox so that it fires fast at an enemy tank
    case fetchingBuilder       // Driving to the builder, which cannot walk back to the tank
    case gettingTrees          // Driving to forest and sending the builder for trees that a goal needs
}

/// The stocks of the tank on this step, for the decisions that do not get the
/// game state.
struct TankStocks {
    var shells: Int32 = 0
    var trees: Int32 = 0
    /// The pillboxes that the tank carries.
    var pills: Int32 = 0
    var armour: Int32 = 0
    var mines: Int32 = 0
}

/// A wall that the tank shoots to rubble, as the place of a pillbox.
struct PillWallWork {
    let tile: TilePos
    /// The step at which the tank started to shoot.
    let startTick: Int
}

/// An attempt to drive onto a hostile base. A base with 10 armour or more
/// stops the tank, so the attempt ends when the base obstructs the tank for
/// `captureObstructedLimit` ticks or the time limit passes.
struct CaptureTry {
    let base: Int
    let startTick: Int32
    /// The tick at which the base started to obstruct the tank, or nil.
    var obstructedSince: Int32?
}

// MARK: - Base Collector Brain

/// A robot brain that captures bases, explores the map, attacks and captures
/// pillboxes, fights enemy tanks and refuels when it runs low. It is a state
/// machine (`BrainState`) on top of the world model, the pathfinder and the
/// steering.
///
/// Use it as the principal class of a robot bundle. Each call of
/// `stepXBoloRobot(with:)` takes one game state and returns the keys and the
/// builder task for it.
public class BaseCollectorBrain: NSObject, GSRobotProtocol {

    // Components
    let world = WorldModel()
    var pathfinder: Pathfinder!
    let steering = SteeringController()
    let aiming = AimingController()
    let dodger = ShellDodger()
    /// The classical fight controller. It also aims and fires outside a fight.
    let classicalFighter = ClassicalFightController()
    /// The controller of the tank in the state `fightingTank`. It also dodges
    /// shells in that state.
    var fightController: FightController = NeuralFightController.fromEnvironment() ?? ClassicalFightController()

    // State
    var state: BrainState = .scanning {
        didSet {
            if state != oldValue {
                NSLog("[Brain] %@ → %@", "\(oldValue)", "\(state)")
                // An attempt to drive onto a base ends with the attack.
                captureTry = nil
                hidingSpot = nil
            }
        }
    }
    var targetBase: BaseInfo?
    var currentPath: PathResult? {
        didSet { pathVersion += 1 }
    }
    /// The number of the current path. It changes each time the path changes.
    var pathVersion = 0
    /// The waypoints of the current path for `debugInfo`, made once per path.
    var debugPath: (version: Int, waypoints: [[Int]])?
    var refuelBase: BaseInfo?
    var tickCount = 0
    /// The game tick of the last game state.
    var gameTick: Int32 = 0
    var replanCounter = 0
    var pathFailCount = 0
    var lastTankTile = TilePos(x: -1, y: -1)
    var progress = ProgressTracker()
    /// True when the tank was alive on the previous step.
    var wasAlive = false
    /// The state of the builder on the previous step: 0 dead, 1 in the tank,
    /// 2 out of the tank.
    var lastBuilderState: Int32 = 1
    var lastHadBoat = false
    var unreachableTargets: [TilePos: Int] = [:]  // pos -> tick when it was blacklisted

    // Exploration state
    /// When the tank saw each part of the map, and the chunks where it could
    /// not reach a place to explore.
    var explorationMemory = ExplorationMemory()
    var exploreTarget: TilePos?
    /// True when the explore target is a place that the tank has not seen for
    /// a long time, and not a place with unknown tiles.
    var exploreIsRevisit = false
    var exploreFailCount = 0
    /// True when a round of exploration with a boat found no place left to
    /// reach. Then the brain stops its search for the unseen bases and
    /// pillboxes, until the tank can reach more of the map.
    var reachableMapSeen = false
    /// The step count of the last spawn of the tank.
    var lastSpawnTick = 0
    /// The tile that the brain drives to while it escapes pillbox range.
    var escapeTarget: TilePos?
    /// The pillbox attack in progress, if any.
    var pillAttack: PillAttack?
    /// The estimated fire interval of each pillbox.
    var pillHeat = PillHeatTracker()
    /// The stocks of the tank on this step.
    var stocks = TankStocks()
    /// The friendly pillbox that the brain shoots to make it fire fast, and
    /// the step count at which it started.
    var angryPill: (pill: Int, startTick: Int)?
    /// The step count at which the builder last left the tank, or nil while
    /// it is in the tank or dead.
    var builderOutSince: Int?
    /// The step count at which the tank gives up the current fetch of the
    /// builder.
    var fetchDeadline = 0
    /// The step count from which the builder, out of the tank, cannot walk
    /// to the tank, or nil while it can.
    var builderBlockedSince: Int?
    /// The step count until which the tank does not wait for its builder,
    /// after a failed fetch.
    var builderWaitPausedUntil = 0
    /// The position of the builder when it last moved, and the step count
    /// of that move.
    var builderStill = (position: Vec2f(x: 0, y: 0), tick: 0)
    /// The step count from which the tank waits for its builder, or nil
    /// while it does not wait.
    var builderWaitSince: Int?
    /// The position of the builder on this step, when it is out of the tank.
    var lastBuilderPosition = Vec2f(x: 0, y: 0)
    /// The river tile on which the builder builds a boat, and the land tile
    /// where the tank waits, while the brain builds a boat.
    var boatSite: (river: TilePos, stand: TilePos)?
    /// The step count until which the budget of trees counts a boat: the brain
    /// needed one at a goal that it could not reach on foot.
    var boatNeededUntil = 0
    /// The step count at which the brain started to build the boat.
    var boatBuildStartTick = 0
    /// The river tiles where the brain could not build a boat.
    var failedBoatSites: Set<TilePos> = []
    /// The position of the tank on this step.
    var lastTankPosition = Vec2f(x: 0, y: 0)
    /// The steps for which a hostile base that stopped the tank stays closed
    /// to paths (a minute).
    let blockedBaseDuration = 3000
    /// The steps for which the tile of an enemy tank that stopped the tank
    /// stays closed to paths (10 seconds). A tank moves, so its tile opens
    /// sooner than a base.
    let blockedTankDuration = 500
    /// The greatest distance in tiles between the centres of two tanks that
    /// touch, with a margin.
    let touchingTankDistance: Float = 1.0
    /// The stocks of each friendly base when the player last saw them, with an
    /// estimate for now. The status panel shows the stocks of only the nearest
    /// friendly base. A base refills slowly, so an empty base stays nearly
    /// empty for a long time.
    var friendlyStocks = FriendlyBaseStocks()
    /// The estimated armour of each hostile base, from the owner changes, the
    /// refill and the hits that the player sees.
    var hostileArmour = BaseArmourEstimates()
    /// The attempt to drive onto the hostile base that the brain attacks, or
    /// nil while the tank shoots it.
    var captureTry: CaptureTry?
    /// The number of the hostile base that the brain aimed to fire at on the
    /// last step, or nil.
    var firedAtBase: Int?
    /// The hits on a hostile base after which the tank tries to drive onto
    /// it, also when the estimate is 10 armour or more, because the estimate
    /// can be too high.
    let speculativeCaptureHits = 6
    /// The distance in tiles from the centre of a base within which a tank
    /// that drives onto it can be stopped by the base.
    let captureStopDistance: Float = 1.6
    /// The ticks of obstruction after which a tank has failed to drive onto a
    /// base (0.4 seconds).
    let captureObstructedLimit: Int32 = 20
    /// The ticks after which an attempt to drive onto a base has failed (5
    /// seconds).
    let captureTimeLimit: Int32 = 250
    /// The armour below which a base counts as empty. A base refills slowly,
    /// 1 armour each 1000/n ticks for n connected players, so 1 each 500
    /// ticks with 2 players. A base with less than this gives a
    /// damaged tank its armour too slowly.
    let emptyBaseArmour: Int32 = 20


    // How often to recalculate path (ticks)
    let replanInterval = 50  // Once per second
    let maxPathFailures = 3  // Give up on target after this many failures
    let unreachableCooldown = 500  // Re-try unreachable targets after ~10 seconds
    let chunkSize = 16  // The size of the chunks of the exploration memory, in tiles
    let maxExploreFailures = 3  // Give up on an explore target after this many failures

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
                NSLog("[Brain] Tank died carrying %d pillboxes and %d trees, builder state %d", stocks.pills, stocks.trees, lastBuilderState)
                NSLog("[Brain] Chase so far: %@ (hits on the tank: %d by tanks, %d by pillboxes, %d unknown)", chaseWatch.summary,
                      chaseWatch.hitCounts.tanks, chaseWatch.hitCounts.pillboxes, chaseWatch.hitCounts.unknown)
                world.deathSpots = Array((world.deathSpots + [lastTankTile]).suffix(maxDeathSpots))
                resetBrainState()
            }
            wasAlive = false
            return cmd
        }
        if !wasAlive {
            // The tank spawned here, at the start or after a death. Its
            // stocks now are those of a new tank.
            respawn.noteSpawn(at: tilePosFromVec2f(gameState.tankposition), shells: gameState.tankshells)
            lastSpawnTick = tickCount
            if respawn.lastSpawnShells != nil && respawnLogged != respawn.deathRefuels {
                respawnLogged = respawn.deathRefuels
                NSLog("[Brain] A new tank has %d shells, so a death %@ the tank", gameState.tankshells,
                      respawn.deathRefuels ? "refuels" : "does not refuel")
            }
        }
        if lastBuilderState != 0 && gameState.builderstate == 0 && wasAlive {
            NSLog("[Brain] Builder lost")
        }
        lastBuilderState = gameState.builderstate
        wasAlive = true

        replanCounter += 1
        if gameState.tankarmor < lastArmour {
            lastHitTick = gameState.tick
        }
        lastArmour = gameState.tankarmor
        stocks = TankStocks(shells: gameState.tankshells, trees: gameState.tanktrees, pills: gameState.tankpillcount,
                            armour: gameState.tankarmor, mines: gameState.tankmines)
        lastBuilderPosition = gameState.builderposition
        lastTankPosition = gameState.tankposition
        world.openBlockedTiles(at: tickCount)

        // Update world model
        world.update(from: gameState)
        gameTick = gameState.tick
        explorationMemory.noteView(from: tilePosFromVec2f(gameState.tankposition), at: tickCount)
        friendlyStocks.update(from: gameState)
        let passedBefore = hostileArmour.passedShells
        hostileArmour.update(from: gameState, firedAt: firedAtBase)
        if hostileArmour.passedShells != passedBefore {
            NSLog("[Brain] A shell flew on past a hostile base at tick %d — it has less than 5 armour", gameState.tick)
        }
        firedAtBase = nil
        updateChaseWatch(gameState: gameState)
        for player in enemyWatch.update(gameState: gameState, enemies: world.enemyTanks) {
            NSLog("[Brain] Hit the tank of player %d: about %.0f armour left", player,
                  enemyWatch.armour(of: player, at: gameState.tick))
        }
        threatWatch.update(world: world, tank: gameState.tankposition, step: tickCount)
        posture = Posture.choose(hasOpponents: world.hasOpponents, threats: threatWatch,
                                 carriedPills: Int(gameState.tankpillcount), at: tickCount)
        world.risk = posture.risk
        pillHeat.update(pills: world.pills, tick: gameState.tick)
        world.hotPills = pillHeat.pills(firingFasterThan: hotPillInterval)

        // Boat status changed — water costs flip, so force a replan
        let currentHasBoat = gameState.tankhasboat != 0
        if currentHasBoat != lastHadBoat {
            NSLog("[Brain] Boat status changed: %@", currentHasBoat ? "got boat" : "lost boat")
            if currentHasBoat && tickCount - lastSpawnTick > 5 {
                // A boat reaches places that the tank could not reach before.
                explorationMemory.forgetFailures()
                reachableMapSeen = false
            }
            currentPath = nil
            replanCounter = replanInterval  // Force immediate replan
        }
        lastHadBoat = currentHasBoat

        let tankTile = tilePosFromVec2f(gameState.tankposition)
        traffic.record(tankTile, onFoot: !currentHasBoat)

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
            // A hostile base with 10 armour or more stops the tank. Paths go
            // through hostile bases, because a tank captures one with 9 armour
            // or less on its way, so close this one to paths for a while.
            if let next = currentPath?.nextWaypoint(from: tankTile), world.tile(at: next) == .hostileBaseTile {
                NSLog("[Brain] A hostile base at (%d, %d) blocks the way", next.x, next.y)
                world.block(next, until: tickCount + blockedBaseDuration)
            }
            // An enemy tank also stops the tank, for example on a road
            // between walls or in front of a base. Close its tile to paths
            // for a short time, so that the path goes around it.
            for enemy in world.enemyTanks where distance(enemy.position, gameState.tankposition) < touchingTankDistance {
                let tile = tilePosFromVec2f(enemy.position)
                if tile != tankTile {
                    NSLog("[Brain] An enemy tank at (%d, %d) blocks the way", tile.x, tile.y)
                    world.block(tile, until: tickCount + blockedTankDuration)
                }
            }
            if state == .attackingPill {
                if let attack = pillAttack, let pill = world.pill(number: attack.pill) {
                    unreachableTargets[pill.pos] = tickCount
                }
                pillAttack = nil
            } else if let target = targetBase {
                unreachableTargets[target.pos] = tickCount
            }
            if let target = exploreTarget {
                explorationMemory.noteFailure(of: chunkFor(target), at: tickCount)
                exploreTarget = nil
            }
            progress.reset()
            currentPath = nil
            state = .scanning
        }

        lastTankTile = tankTile
        updateRefuelsByDeath(tankTile: tankTile)

        // Check for critical situations that override current state. Under a
        // pillbox's fire, the attack ends the fight itself: a turn away costs
        // more armour.
        let underPillFire = state == .attackingPill && (pillAttack?.underFire ?? false)
        fightOrFlight = makeFightOrFlight(gameState: gameState, tankTile: tankTile)
        if shouldRetreat(gameState: gameState) && state != .retreatingToRefuel && state != .refueling && !underPillFire
            && fightOrFlight.advice != .fight {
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
        considerAngeringPill(gameState: gameState)
        considerLeavingFireLine(gameState: gameState, tankTile: tankTile)
        considerFetchingBuilder(gameState: gameState, tankTile: tankTile)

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
        case .buildingBoat:
            handleBuildingBoat(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .angeringPill:
            handleAngeringPill(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .fetchingBuilder:
            handleFetchingBuilder(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .gettingTrees:
            handleGettingTrees(cmd: cmd, gameState: gameState, tankTile: tankTile)
        }

        // Fire at an enemy tank in the line of fire, in any state. The fight
        // controller fires in a fight.
        if state != .fightingTank {
            fireAtEnemyInLine(cmd: cmd, gameState: gameState)
        }

        waitForBuilder(cmd: cmd, gameState: gameState, tankTile: tankTile)
        useBuilder(cmd: cmd, gameState: gameState, tankTile: tankTile)

        // With no goal, stop: the tank keeps its speed until it brakes, and
        // it can coast into the sea.
        if goalTile == nil && !cmd.accelerate && !cmd.decelerate {
            cmd.decelerate = true
        }

        // Change speed when a shell will hit the tank. Under a pillbox's fire
        // the tank faces the pillbox, and a change of speed does not help. The
        // fight controller dodges in a fight.
        if state != .fightingTank && !(state == .attackingPill && (pillAttack?.underFire ?? false)) {
            applyShellDodging(cmd: cmd, gameState: gameState)
        }

//        NSLog("[Cmd] accel=%d decel=%d left=%d right=%d",
//              cmd.accelerate ? 1 : 0, cmd.decelerate ? 1 : 0,
//              cmd.left ? 1 : 0, cmd.right ? 1 : 0)

        return cmd
    }

    // MARK: - State of attacks, fights and the builder

    /// True when exploration may take a boat: after a round of exploration
    /// on foot found nothing more to explore, for other islands. Without
    /// this, a tank that boards a boat explores the open sea along the coast.
    var exploreByBoat = false
    /// The number of the player whose tank the brain fights.
    var fightPlayer: Int?
    /// The last tick at which the brain had a clear shot at its fight
    /// target.
    var fightClearTick: Int32 = 0
    /// The tick before which the brain does not start a new fight.
    var fightCooldownUntil: Int32 = 0
    /// The work that the builder went out for last, or nil when the builder
    /// went out for nothing that the brain checks.
    var builderJob: BuilderJob?
    /// The tiles where the builder could not put a pillbox down.
    var failedPlacements: Set<TilePos> = []
    /// The wall that the tank shoots to rubble so that the builder can put a
    /// pillbox there, or nil.
    var pillWallWork: PillWallWork?
    /// The trip for trees in progress, if any.
    var treeTrip: TreeTrip?
    /// The step count before which the brain does not start a trip for trees.
    var treeTripBlockedUntil = 0
    /// The tiles within `treeDetourRadius` of forest, and the step count at
    /// which the brain made the map. Nil before the first map.
    var nearForest: [Bool]?
    var nearForestTick = 0
    /// The tiles where the builder could not build a road or get trees.
    var failedRoads: Set<TilePos> = []
    /// How often the tank drove onto each tile on foot in this game.
    var traffic = TileTraffic()
    /// The times of the last threats from other players.
    var threatWatch = ThreatWatch()
    /// The estimated armour of each enemy tank.
    var enemyWatch = EnemyWatch()
    /// The hits for each second of chase that each enemy tank lands.
    var chaseWatch = ChaseWatch()
    /// The sum of the hits for each second of chase that the enemy tanks that
    /// hunt the tank land, on the last step. Several hunters hit more often
    /// than one.
    var huntersRate: Float = 0
    /// The sum of the hits for each second of chase that all the opponents land,
    /// on the last step.
    var opponentsRate: Float = 0
    /// The forest tile where the tank hides during a retreat, or nil.
    var hidingSpot: HidingSpot?
    /// The step count before which the tank does not hide.
    var hidingBlockedUntil = 0
    /// The game tick of the last fall of the tank's armour, and the armour on
    /// the last step. A tank on a base gains armour, so a fall is a hit.
    var lastHitTick: Int32 = -10000
    var lastArmour: Int32 = 0
    /// The weighing of a retreat against a fight, made on each step.
    var fightOrFlight = FightOrFlight(armour: Float(kMaxArmor), shells: 0, threat: nil, baseTiles: nil, profileRetreatArmour: 0)
    /// The stance that the brain chose at the last step.
    var posture = Posture.alone
    /// The tiles of pillboxes that the brain could not attack, and the step
    /// count before which it does not try again.
    var pillRetryAfter: [TilePos: Int] = [:]
    /// The way to get a firing spot for each pillbox, and the step count at
    /// which the brain found it. Nil means that the brain found no way.
    var attackWays: [Int: (tick: Int, way: PillAttackWay?)] = [:]

    /// What the tank learned about its respawns: where it spawned, and
    /// whether a new tank has the stocks to attack.
    var respawn = RespawnModel()
    /// The last value of `respawn.deathRefuels` that the brain wrote to the
    /// log.
    var respawnLogged = false
    /// True when a death refuels the tank for less than a trip to a base, and
    /// the tank carries no pillbox. Then the tank acts at low stocks
    /// instead of a long drive to a base. The brain updates it on each step.
    var refuelsByDeath = false
    /// True when the last check found a death cheaper than a trip to a base,
    /// without the rule for carried pillboxes.
    var deathIsCheaper = false
    /// The tiles where the tank spawned. The game spawns the tank at the
    /// starts of the map, in a boat.
    var spawnPoints: Set<TilePos> { respawn.points }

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
    var isMovingState: Bool {
        switch state {
        case .retreatingToRefuel:
            // A tank that hides in forest waits on purpose.
            return hidingSpot?.arrivedTick == nil
        case .navigatingToBase, .exploring, .escaping, .fetchingBuilder:
            return true
        case .gettingTrees:
            // The tank waits next to the forest while the builder works.
            return treeTrip.map { distance($0.forest.vec2f, lastTankPosition) > treeTripStopDistance } ?? false
        case .buildingBoat:
            return boatSite.map { tilePosFromVec2f(lastTankPosition) != $0.stand } ?? false
        case .attackingPill:
            return !(pillAttack?.underFire ?? false)
        case .scanning, .attackingBase, .refueling, .fightingTank, .angeringPill:
            return false
        }
    }

    /// The tile that the brain drives to in its current state, if any.
    var goalTile: TilePos? {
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
        case .buildingBoat:
            return boatSite?.stand
        case .angeringPill:
            return angryPill.flatMap { world.pill(number: $0.pill)?.pos }
        case .fetchingBuilder:
            return tilePosFromVec2f(lastBuilderPosition)
        case .gettingTrees:
            return treeTrip?.forest
        case .scanning:
            return nil
        }
    }

    // MARK: - State Handlers

    func handleScanning(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        // Don't stand still while deciding — if we're in danger, keep moving.
        // If we're on a friendly base, decelerate (refuel while thinking).
        let onFriendlyBase = world.base(at: tankTile)?.ownership == .friendly
        let inDanger = !world.pillsThreatening(tankTile).isEmpty

        if onFriendlyBase {
            cmd.decelerate = true  // Park on base to refuel
        } else if inDanger {
            cmd.accelerate = true  // Keep moving — don't be a sitting duck
        }

        // Look for the best target base. Neutral bases come first; before a
        // hostile base, the tank takes its carried pillboxes to the fort.
        let target = pickTargetBase(tankTile: tankTile)
        if startTreeTripForPills(gameState: gameState, tankTile: tankTile) {
            // The builder needs trees to put the carried pillboxes down.
        } else if let pill = nearDeadPill(tankTile: tankTile) {
            NSLog("[Brain] Dead pillbox %d near — picking it up", pill.number)
            startPillAttack(pill)
        } else if target?.ownership != .neutral, let delivery = pillDeliveryBase(tankTile: tankTile) {
            NSLog("[Brain] Taking %d pillboxes to the fort base at (%d, %d)", stocks.pills, delivery.pos.x, delivery.pos.y)
            if let fort = fortBase(near: tankTile), !baseGroup(of: fort).contains(where: { $0.number == delivery.number }) {
                NSLog("[Brain] The fort base at (%d, %d) has no free tile — pillboxes go to another base", fort.pos.x, fort.pos.y)
            }
            refuelBase = delivery
            replanCounter = replanInterval
            state = tankTile == delivery.pos ? .refueling : .retreatingToRefuel
        } else if target?.ownership != .neutral, let pill = fortPillTarget(tankTile: tankTile, gameState: gameState) {
            // A pillbox near the fort, for the fort.
            NSLog("[Brain] Pillbox %d for the fort", pill.number)
            startPillAttack(pill)
        } else if let target = target {
            targetBase = target
            NSLog("[Brain] Target: %@ base at (%d, %d)", "\(target.ownership)", target.pos.x, target.pos.y)
            planPathToTarget(from: tankTile, to: target.pos, breakWalls: true)
            state = .navigatingToBase
        } else if let pill = pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: false) {
            // A dead pillbox only needs the tank to drive over it.
            startPillAttack(pill)
        } else if world.neutralBases.contains(where: { unreachableTargets[$0.pos] != nil }),
                  needsBoat(gameState: gameState, tankTile: tankTile, ignoringTrees: true),
                  let site = world.boatBuildSite(near: tankTile, excluding: failedBoatSites),
                  startBuildingBoatOrGetTrees(at: site, gameState: gameState, tankTile: tankTile) {
            // A neutral base that the tank cannot reach on foot may be on
            // another island.
        } else if let pill = siegePillTarget(tankTile: tankTile, gameState: gameState) {
            // Every hostile base has a pillbox in range: take one of those
            // pillboxes, so that a base opens.
            NSLog("[Brain] Pillbox %d guards a hostile base", pill.number)
            startPillAttack(pill)
        } else if needsShellsFirst(tankTile: tankTile) {
            // Without shells, exploration finds targets that the tank cannot
            // attack, so it refuels first.
            park(cmd: cmd, gameState: gameState, tankTile: tankTile)
        } else if hasUnseenTargetsToFind {
            // Explore the map to find the bases and pillboxes that the player
            // has not seen, before the long fights with live pillboxes. After
            // a round on foot, other islands need a boat.
            if exploreByBoat, needsBoat(gameState: gameState, tankTile: tankTile, ignoringTrees: true),
               let site = world.boatBuildSite(near: tankTile, excluding: failedBoatSites),
               startBuildingBoatOrGetTrees(at: site, gameState: gameState, tankTile: tankTile) {
                // The boat or the trees for it come first.
            } else {
                transitionToExploring(tankTile: tankTile)
            }
        } else if let pill = guardPillTarget(tankTile: tankTile, gameState: gameState) {
            // A pillbox that covers a friendly base comes before any other
            // live pillbox.
            NSLog("[Brain] Pillbox %d covers a friendly base — taking it first", pill.number)
            startPillAttack(pill)
        } else if let pill = pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true) {
            startPillAttack(pill)
        } else if mayRevisit(tankTile: tankTile) {
            // Nothing else is useful. Look at a part of the map that the tank
            // has not seen for a long time.
            transitionToExploring(tankTile: tankTile)
        } else {
            // Nothing to capture and nothing left to explore: park safely.
            park(cmd: cmd, gameState: gameState, tankTile: tankTile)
        }
    }

    func startPillAttack(_ pill: PillInfo) {
        NSLog("[Brain] Target: pillbox %d at (%d, %d), armour %d", pill.number, pill.pos.x, pill.pos.y, pill.armorLevel)
        pillAttack = PillAttack(pill: pill.number)
        currentPath = nil
        replanCounter = replanInterval
        state = .attackingPill
    }

    /// Waits safely when the brain has nothing to do: it refuels on a friendly
    /// base that no pillbox covers, or leaves pillbox range, or stops.
    func park(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        // A tank with nothing to do gets the trees that its next goals need.
        if startTreeTripForStock(gameState: gameState, tankTile: tankTile) {
            return
        }
        if let base = refuelBaseCandidate(near: tankTile) {
            if tankTile != base.pos && world.isOnFireLine(base.pos.vec2f) {
                // A friendly pillbox fires along this base. Wait until the
                // enemy tank moves.
                cmd.decelerate = true
                return
            }
            refuelBase = base
            if tankTile == base.pos {
                // Already parked on the base, which refuels the tank. Stay in
                // this state, so that the brain sees a new target at once.
                cmd.decelerate = true
            } else {
                state = .retreatingToRefuel
                replanCounter = replanInterval
            }
        } else if stocks.shells <= Int32(kLowShellsThreshold) || coveredBaseNeedsStock,
                  let base = baseUnderCalmFire(near: tankTile) {
            // Without shells the tank can do little, so it refuels under the
            // fire of one calm pillbox. The same holds when a pillbox covers
            // a friendly base and the tank lacks what it needs to take it: the
            // tank refuels there, and then takes the pillbox.
            refuelBase = base
            if tankTile == base.pos {
                cmd.decelerate = true
            } else {
                NSLog("[Brain] No safe base — refuelling under a calm pillbox at (%d, %d)", base.pos.x, base.pos.y)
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

    /// Returns a live pillbox of an enemy player in range of a hostile base
    /// to attack, or nil when the tank has no hostile base to take or no such
    /// pillbox is ready to attack. The brain attacks a hostile base only when
    /// no live hostile pillbox covers it, so without this a player whose
    /// pillboxes cover all of their bases keeps them. A neutral pillbox that
    /// is ready to attack comes first, and then this returns nil: it has no
    /// pillbox of its own side next to it and no tank of an owner near, so it
    /// is an easier target. The last goal takes it (`pickTargetPill`).
    func siegePillTarget(tankTile: TilePos, gameState: GSRobotGameState) -> PillInfo? {
        let guarded = world.hostileBases.filter { !world.pillsInRange($0.pos).isEmpty }
        guard !guarded.isEmpty else { return nil }
        if pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true,
                          where: { $0.owner < 0 && $0.armorLevel > 0 }) != nil {
            return nil
        }
        return pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true) { pill in
            pill.armorLevel > 0 && pill.owner >= 0
                && guarded.contains { $0.pos.floatDistance(to: pill.pos) <= WorldModel.pillRange }
        }
    }

    /// Returns true when the tank has too few shells to attack and can get
    /// shells on a friendly base. Then exploration waits: a neutral base needs
    /// no shells, but every other target does. A tank whose bases have no
    /// shells to give goes on without them.
    func needsShellsFirst(tankTile: TilePos) -> Bool {
        return stocks.shells <= Int32(kLowShellsThreshold) && world.neutralBases.isEmpty
            && (shellsAvailable(near: tankTile) >= RefuelPlanner.goOnShells || baseUnderCalmFire(near: tankTile) != nil)
    }

    /// Returns the nearest friendly base, not empty, that only one calm
    /// hostile pillbox can fire at, or nil when there is none. A calm
    /// pillbox takes 5 armour each 100 ticks, and a base gives 5 armour each
    /// 50 ticks, so the tank can refuel there.
    func baseUnderCalmFire(near tankTile: TilePos) -> BaseInfo? {
        let candidates = world.friendlyBases.filter { base in
            let threats = world.pillsThreatening(base.pos)
            return !emptyBases.contains(base.number) && threats.count == 1
                && pillHeat.fireInterval(of: threats[0].number) >= PillHeatTracker.calmInterval
        }
        return candidates.min { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
    }

    func handleEscaping(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let target = escapeTarget,
              !world.pillsThreatening(tankTile).isEmpty || world.isOnFireLine(gameState.tankposition) else {
            escapeTarget = nil
            state = .scanning
            cmd.decelerate = true
            return
        }
        // A fire line moves with the enemy tank, so the tile can lose its
        // clearance.
        if world.isOnFireLine(target.vec2f, margin: WorldModel.fireLineClearance),
           let next = world.nearestSafeTile(from: tankTile), next != target {
            escapeTarget = next
            replanCounter = replanInterval
            return handleEscaping(cmd: cmd, gameState: gameState, tankTile: tankTile)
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

    func handleNavigating(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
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

        // A tank that carries pillboxes does not attack a base.
        if target.ownership == .hostile && !posture.attacksBases {
            NSLog("[Brain] Carrying %d pillboxes — not going to the hostile base at (%d, %d)", stocks.pills, target.pos.x, target.pos.y)
            currentPath = nil
            state = .scanning
            return
        }

        // Check if we've arrived at the target.
        // Use tile adjacency (Manhattan distance) not Euclidean distance,
        // because Euclidean < 2.0 can mean "close but with a wall between us".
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

    func handleAttacking(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let target = targetBase else {
            state = .scanning
            return
        }

        // A tank that carries pillboxes does not attack a base.
        if !posture.attacksBases && world.base(at: target.pos)?.ownership == .hostile {
            NSLog("[Brain] Carrying %d pillboxes — leaving the hostile base at (%d, %d)", stocks.pills, target.pos.x, target.pos.y)
            currentPath = nil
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

        // A base with less than 10 armour does not stop the tank: drive onto
        // it to capture it. The estimate can be wrong, so the tank also tries
        // after some hits, and shoots again when the base stops it.
        let estimate = hostileArmour.armour(of: target.number, at: gameState.tick) ?? BaseArmourEstimates.maxArmour
        let weakened = estimate < BaseArmourEstimates.blockingArmour
        let driveOn = weakened || hostileArmour.hitsSinceTry(of: target.number) >= speculativeCaptureHits
            || captureTry?.base == target.number
        if driveOn && driveOntoBase(target, cmd: cmd, gameState: gameState) {
            // The tank drives onto the base and shoots it on the way.
        } else if distToTarget > 4.0 + 1.5 {
            // Stop within firing range. A tank cannot drive backwards, so a
            // tank nearer than that stays and fires: a hostile base stops
            // the shell even when the tank is next to it.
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

        // Aim and fire at the base. A hostile base with 5 armour or more
        // stops shells, and a shell goes through a base with less. So the tank
        // does not fire while it drives onto a base that the estimate puts
        // below 5.
        let aimResult = aiming.aimAtSolid(tile: target.pos, gameState: gameState)
        let current = hostileArmour.armour(of: target.number, at: gameState.tick) ?? BaseArmourEstimates.maxArmour
        let shellsPass = driveOn && current < BaseArmourEstimates.hitDamage
        cmd.gunup = aimResult.gunup
        cmd.gundown = aimResult.gundown
        cmd.fire = aimResult.fire && !shellsPass
        if cmd.fire {
            firedAtBase = target.number
        }

        // Retreat for shells, unless the shells that are left can bring the
        // base below 10 armour: a capture needs no shells.
        let shells = gameState.tankshells
        if shells <= Int32(kLowShellsThreshold)
            && estimate - BaseArmourEstimates.hitDamage * Float(shells) >= BaseArmourEstimates.blockingArmour {
            NSLog("[Brain] Out of shells at a base with about %.0f armour — refuelling", estimate)
            transitionToRetreat(tankTile: tankTile)
        }
    }

    /// Steers the tank onto the hostile base `target` and returns true. When
    /// the base stops the tank or the attempt takes too long, it records that
    /// the base has at least 10 armour and returns false.
    func driveOntoBase(_ target: BaseInfo, cmd: GSRobotCommandState, gameState: GSRobotGameState) -> Bool {
        if captureTry?.base != target.number {
            captureTry = nil
        }
        var attempt = captureTry ?? CaptureTry(base: target.number, startTick: gameState.tick)
        if captureTry == nil {
            NSLog("[Brain] Driving onto the base at (%d, %d) at tick %d, about %.0f armour",
                  target.pos.x, target.pos.y, gameState.tick, hostileArmour.armour(of: target.number, at: gameState.tick) ?? -1)
        }
        let near = distance(gameState.tankposition, target.pos.vec2f) < captureStopDistance
        if near && gameState.tankobstructed {
            attempt.obstructedSince = attempt.obstructedSince ?? gameState.tick
        } else {
            attempt.obstructedSince = nil
        }
        let stopped = attempt.obstructedSince.map { gameState.tick &- $0 >= captureObstructedLimit } ?? false
        if stopped || gameState.tick &- attempt.startTick >= captureTimeLimit {
            NSLog("[Brain] The base at (%d, %d) stops the tank at tick %d — it has 10 armour or more", target.pos.x, target.pos.y, gameState.tick)
            hostileArmour.noteBlocked(target.number, at: gameState.tick)
            captureTry = nil
            return false
        }
        captureTry = attempt
        let steer = steering.steerToward(target: target.pos.vec2f, gameState: gameState)
        applySteeringToCmd(steer, cmd: cmd)
        return true
    }

    func handleRetreating(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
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

        if handleHiding(cmd: cmd, gameState: gameState, tankTile: tankTile) {
            return
        }

        // Check if we've arrived
        // A base refuels a tank on its tile.
        if tankTile == base.pos && gameState.tankspeed < 1.0 {
            state = .refueling
            return
        }

        // Near the base, brake in time to stop on it: a tank that slides
        // past a base on the coast drowns.
        if distToBase <= stoppingDistance(speed: gameState.tankspeed) + 2.0
            && world.shellPathIsClear(from: gameState.tankposition, to: base.pos)
            && !world.lineCrossesBlockedTile(from: gameState.tankposition, to: base.pos) {
            let steer = steering.steerToward(target: base.pos.vec2f, gameState: gameState, stopAtTarget: true)
            applySteeringToCmd(steer, cmd: cmd)
            return
        }

        // The stocks of a base that the tank passes can differ from the
        // estimate. Change to a base that serves the tank better.
        if replanCounter >= replanInterval, distToBase > 3,
           pillDeliveryBase(tankTile: tankTile)?.number != base.number,
           let better = betterBase(than: base, near: tankTile) {
            logRefuelChoice("Changing the refuel base to", base: better)
            refuelBase = better
            currentPath = nil
            replanCounter = replanInterval
            return
        }

        // Replan periodically (not every tick — A* is expensive). When no
        // path leads to this base, for example because an enemy tank blocks
        // it, refuel on another one.
        if replanCounter >= replanInterval && !planPathToTarget(from: tankTile, to: base.pos, avoidingTanks: true),
           let other = rankedRefuelBases(near: tankTile, excluding: [base.number]).first?.base {
            NSLog("[Brain] No path to the base at (%d, %d) — refuelling at (%d, %d)",
                  base.pos.x, base.pos.y, other.pos.x, other.pos.y)
            refuelBase = other
            // Plan to the other base now. When no path leads there either, the
            // next try waits for the replan interval, so that two blocked
            // bases do not cost a full search in each step.
            planPathToTarget(from: tankTile, to: other.pos, avoidingTanks: true)
            return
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

    func handleRefueling(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        // Stay on the base - brake
        cmd.decelerate = true
        defendBase(cmd: cmd, gameState: gameState)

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

            // A live pillbox that covers this base fires at the tank each time
            // that it comes. As soon as the tank can fight, it goes to take
            // that pillbox, and does not wait for a full stock under its fire.
            if !world.pillsInRange(base.pos).isEmpty,
               let pill = guardPillTarget(tankTile: tankTile, gameState: gameState) {
                NSLog("[Brain] The base at (%d, %d) is under the pillbox %d — going to take it", base.pos.x, base.pos.y, pill.number)
                state = .scanning
                return
            }

            // When the base has nothing more to give, do not wait for the
            // slow refill: go on when the tank has enough, else refuel on a
            // base that serves it better. While the builder puts carried
            // pillboxes down here, stay.
            if !isPlacingPill(on: base, tankTile: tankTile) {
                switch decision(onBase: base, tankTile: tankTile) {
                case .stay:
                    break
                case .goOn:
                    NSLog("[Brain] Base at (%d, %d) has nothing more to give and the tank has enough — going on", base.pos.x, base.pos.y)
                    state = .scanning
                    return
                case .moveTo(let other):
                    logRefuelChoice("The base at (\(base.pos.x), \(base.pos.y)) has nothing more to give — refuelling at", base: other)
                    refuelBase = other
                    currentPath = nil
                    replanCounter = replanInterval
                    state = .retreatingToRefuel
                    return
                }
            }
        }

        // Shoot the wall that the builder needs for the next pillbox.
        if let base = refuelBase {
            shootPillWall(on: base, cmd: cmd, gameState: gameState, tankTile: tankTile)
        }

        // Wait until fully restocked — especially armor, since we
        // retreated because we were damaged. Don't leave early.
        let fullyStocked = gameState.tankshells >= Int32(kMaxShells - 2)
            && gameState.tankarmor >= Int32(kMaxArmor - 2)
            && gameState.tankmines >= Int32(kMaxMines / 2)

        // Stay while the builder can put a carried pillbox down here.
        let placing = refuelBase.map { isPlacingPill(on: $0, tankTile: tankTile) } ?? false
        if fullyStocked && !placing {
            state = .scanning
        }
    }

    func handleExploring(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        if needsShellsFirst(tankTile: tankTile) {
            NSLog("[Brain] Out of shells — refuelling before exploring")
            exploreTarget = nil
            state = .scanning
            return
        }
        // Check if a base target has appeared while exploring
        if let target = pickTargetBase(tankTile: tankTile) {
            targetBase = target
            planPathToTarget(from: tankTile, to: target.pos, breakWalls: true)
            state = .navigatingToBase
            return
        }

        // Check if we can already see the explore target chunk (no need to walk right up to it)
        if let target = exploreTarget {
            if exploreTargetIsDone(target) {
                // We can see it from here — pick a new target
                exploreTarget = nil
                exploreFailCount = 0
            }
        }

        if exploreTarget == nil {
            if hasUnseenTargetsToFind, let target = pickExploreTarget(tankTile: tankTile) {
                exploreTarget = target
                exploreIsRevisit = false
                exploreFailCount = 0
                NSLog("[Brain] Explore target: (%d, %d)", target.x, target.y)
                if !planPathToTarget(from: tankTile, to: target, breakWalls: true, allowBoats: exploreByBoat) {
                    // Can't reach this place — note its chunk and try another
                    explorationMemory.noteFailure(of: chunkFor(target), at: tickCount)
                    exploreTarget = nil
                    return
                }
            } else if hasUnseenTargetsToFind {
                // Every place is explored or unreachable. A round on foot is
                // followed by a round with a boat, which may reach more. After
                // that round, the tank stops looking for unseen targets.
                if exploreByBoat {
                    NSLog("[Brain] The reachable map has been seen — no more exploring for unseen targets")
                    reachableMapSeen = true
                } else {
                    NSLog("[Brain] Nothing more to explore on foot — exploring with a boat")
                    exploreByBoat = true
                    explorationMemory.forgetFailures()
                }
                state = .scanning
                return
            } else if mayRevisit(tankTile: tankTile), let target = pickRevisitTarget(tankTile: tankTile) {
                exploreTarget = target
                exploreIsRevisit = true
                exploreFailCount = 0
                NSLog("[Brain] Revisiting (%d, %d), not seen for %d seconds", target.x, target.y,
                      (explorationMemory.ticksSinceSeen(target, at: tickCount) ?? 0) / kTicksPerSec)
                if !planPathToTarget(from: tankTile, to: target, breakWalls: true, allowBoats: exploreByBoat) {
                    explorationMemory.noteFailure(of: chunkFor(target), at: tickCount)
                    exploreTarget = nil
                    exploreIsRevisit = false
                    return
                }
            } else {
                state = .scanning
                return
            }
        }

        // A visit to a place that the tank has not seen for a long time has
        // the lowest priority: the brain chooses its goal again each second.
        if exploreIsRevisit && replanCounter >= replanInterval {
            exploreTarget = nil
            exploreIsRevisit = false
            state = .scanning
            return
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
                    explorationMemory.noteFailure(of: chunkFor(target), at: tickCount)
                }
                exploreTarget = nil
                exploreIsRevisit = false
                exploreFailCount = 0
            }
        }
    }

    // MARK: - State Reset

    func resetBrainState() {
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
        captureTry = nil
        fightPlayer = nil
        hidingSpot = nil
        angryPill = nil
        treeTrip = nil
        boatNeededUntil = 0
        exploreFailCount = 0
        // Keep the exploration memory: a place that the tank could not reach
        // stays so after a respawn.
        exploreIsRevisit = false
    }

    // MARK: - Decision Making

    /// Returns true when the tank needs to refuel and a friendly base exists
    /// to refuel on. Without such a base, the brain goes on and avoids danger.
    func shouldRetreat(gameState: GSRobotGameState) -> Bool {
        return Float(gameState.tankarmor) <= fightOrFlight.retreatArmour && !refuelsByDeath
            && world.nearestSafeFriendlyBase(to: tilePosFromVec2f(gameState.tankposition)) != nil
    }

    /// Returns the weighing of a retreat against a fight for the enemy tank
    /// that is nearest to the tank, with the distance to the best refuel base.
    func makeFightOrFlight(gameState: GSRobotGameState, tankTile: TilePos) -> FightOrFlight {
        let tank = gameState.tankposition
        var threat: TankThreat?
        var baseTiles: Float?
        if let enemy = world.enemyTanks.min(by: { distance($0.position, tank) < distance($1.position, tank) }) {
            let dist = distance(enemy.position, tank)
            if dist <= FightOrFlight.hunterDistance && dist > 0.01 {
                let approach = approachSpeed(of: enemy, toward: tank)
                threat = TankThreat(player: enemy.player, distance: dist, approach: approach,
                                    armour: enemyWatch.armour(of: enemy.player, at: gameState.tick),
                                    chaseRate: huntersRate,
                                    canShoot: dist <= fightEngageDistance && hasClearShot(at: enemy, gameState: gameState)
                                        && gameState.tankhasboat == 0)
                baseTiles = rankedRefuelBases(near: tankTile).first.map { $0.base.pos.floatDistance(to: tankTile) * 1.25 }
            }
        }
        return FightOrFlight(armour: Float(gameState.tankarmor), shells: Float(gameState.tankshells), threat: threat,
                             baseTiles: baseTiles, profileRetreatArmour: Float(world.risk.retreatArmour))
    }

    /// The numbers of the friendly bases that are nearly out of armour, by the
    /// estimate of their stocks.
    var emptyBases: Set<Int> {
        Set(world.friendlyBases.filter { base in
            friendlyStocks.estimate(of: base.number, at: gameTick).map { $0.armour < Float(emptyBaseArmour) } ?? false
        }.map(\.number))
    }

    /// Returns the safe friendly base to refuel on: the base for the carried
    /// pillboxes when it has armour, else the base with the lowest refuel
    /// cost (see `rankedRefuelBases`).
    func refuelBaseCandidate(near tankTile: TilePos) -> BaseInfo? {
        if let delivery = pillDeliveryBase(tankTile: tankTile), !emptyBases.contains(delivery.number) {
            return delivery
        }
        return rankedRefuelBases(near: tankTile).first?.base
    }

    func transitionToRetreat(tankTile: TilePos) {
        state = .retreatingToRefuel
        if let threat = fightOrFlight.threat, fightOrFlight.isHunted {
            NSLog("[Brain] Retreating at %.0f armour from the tank of player %d, %.1f tiles away, with about %.0f armour, "
                  + "which hits %.2f times a second; the retreat armour is %.0f, the profile %.0f",
                  fightOrFlight.armour, threat.player, threat.distance, threat.armour, threat.chaseRate,
                  fightOrFlight.retreatArmour, fightOrFlight.profileRetreatArmour)
        }
        refuelBase = refuelBaseCandidate(near: tankTile)
        if let base = refuelBase {
            logRefuelChoice("Refuelling at", base: base)
        }
        currentPath = nil
        replanCounter = replanInterval // Force immediate replan
    }

    /// Pick the best target base to go after, skipping recently-unreachable targets.
    func pickTargetBase(tankTile: TilePos) -> BaseInfo? {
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
        // A weakened base is an unfinished target: its capture needs no
        // shells, and each armour point that is left adds half a tile to its
        // cost.
        func armour(_ base: BaseInfo) -> Float {
            return hostileArmour.armour(of: base.number, at: gameTick) ?? BaseArmourEstimates.maxArmour
        }
        func hostileCost(_ base: BaseInfo) -> Float {
            return cost(base) + 0.5 * armour(base)
        }
        let canShoot = stocks.shells > Int32(kLowShellsThreshold)
        // A tank that carries pillboxes to put down does not attack a base:
        // the pillboxes that it drops when it dies go to the enemy.
        guard posture.attacksBases else { return nil }
        if let best = world.hostileBases.filter({ base in
            isReachable(base) && world.pillsInRange(base.pos).isEmpty
                && (canShoot || armour(base) < BaseArmourEstimates.blockingArmour)
        }).min(by: { hostileCost($0) < hostileCost($1) }) {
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
    /// boat keeps it until it lands. With `avoidingTanks`, the path keeps
    /// away from the enemy tanks in sight.
    @discardableResult
    func planPathToTarget(from: TilePos, to: TilePos, breakWalls: Bool = false, allowBoats: Bool = true,
                          avoidingTanks: Bool = false) -> Bool {
        replanCounter = 0
        updateTreeDetour()
        pathfinder.tankThreats = avoidingTanks
            ? world.enemyTanks.map { Pathfinder.TankAvoidance(position: $0.position, weight: avoidanceWeight(of: $0.player)) }
            : []
        defer { pathfinder.tankThreats = [] }
        currentPath = pathfinder.findPath(from: from, to: to, breakWalls: breakWalls && stocks.shells >= wallBreakMinShells,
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

    // MARK: - Shell Dodging

    /// Changes the speed when a shell will hit the tank, and keeps the turn
    /// commands of the steering.
    func applyShellDodging(cmd: GSRobotCommandState, gameState: GSRobotGameState) {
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

    func applySteeringToCmd(_ steer: SteeringOutput, cmd: GSRobotCommandState) {
        if steer.accelerate { cmd.accelerate = true }
        if steer.decelerate { cmd.decelerate = true }
        if steer.left { cmd.left = true }
        if steer.right { cmd.right = true }
    }
}
