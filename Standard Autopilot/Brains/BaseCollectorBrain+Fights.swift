//
//  BaseCollectorBrain+Fights.swift
//  Standard Autopilot
//
//  Fights enemy tanks.
//

import Foundation
import BoloKit

extension BaseCollectorBrain {

    // MARK: - Tank Fights

    /// The distance within which the brain fights an enemy tank.
    var fightEngageDistance: Float { 6.5 }
    /// The distance beyond which the brain stops a fight.
    var fightDisengageDistance: Float { 9.0 }
    /// The armour that the tank needs to start a fight.
    var fightMinArmour: Int32 { 20 }
    /// The distance that the tank keeps from the enemy in a fight.
    var fightRange: (min: Float, max: Float) { (3.5, 5.5) }

    /// The enemy tank that the brain fights now.
    var fightTarget: EnemyTank? {
        guard state == .fightingTank, let player = fightPlayer else { return nil }
        return world.enemyTanks.first { $0.player == player }
    }
    /// The ticks without a clear shot after which the brain stops a fight,
    /// and the ticks before it starts the next one.
    var fightBlockedTicks: Int32 { 100 }
    var fightCooldownTicks: Int32 { 250 }

    /// Returns true when the tank can shoot `enemy` now: the line of fire is
    /// clear, and the enemy is not on a base, which would stop the shells.
    func hasClearShot(at enemy: EnemyTank, gameState: GSRobotGameState) -> Bool {
        let enemyTile = tilePosFromVec2f(enemy.position)
        return world.base(at: enemyTile) == nil
            && world.shellPathIsClear(from: gameState.tankposition, to: enemyTile)
    }

    /// Starts a fight when an enemy tank is near and the tank is fit to
    /// fight, or when `fightOrFlight` advises a fight: then the tank also
    /// fights during a retreat and with little armour. A tank that escapes or
    /// stands under a pillbox's fire goes on with that, a weak tank on a base
    /// fires from the base (`defendBase`), and a tank in a boat does not
    /// fight.
    func considerFight(gameState: GSRobotGameState) {
        // A fight that the tank can win, or that costs less than the way to a
        // base, starts also during a retreat and with little armour.
        let mustFight = fightOrFlight.advice == .fight
        switch state {
        case .retreatingToRefuel where !mustFight:
            return
        case .escaping, .fightingTank, .angeringPill:
            return
        case .attackingPill where pillAttack?.underFire ?? false:
            return
        case .refueling where gameState.tankarmor < fightMinArmour:
            // A weak tank on a base stays on it and fires from there
            // (`defendBase`).
            return
        default:
            break
        }
        guard mustFight || gameState.tankarmor >= fightMinArmour, gameState.tankshells > Int32(kLowShellsThreshold),
              gameState.tankhasboat == 0, mustFight || gameState.tick >= fightCooldownUntil else { return }
        let near = world.enemyTanks
            .map { (tank: $0, dist: distance(gameState.tankposition, $0.position)) }
            .filter { $0.dist <= fightEngageDistance && hasClearShot(at: $0.tank, gameState: gameState) }
            .min { $0.dist < $1.dist }
        guard let enemy = near else { return }
        NSLog("[Brain] Fighting the tank of player %d with %d armour against about %.0f (%@)", enemy.tank.player,
              gameState.tankarmor, enemy.tank.player == fightOrFlight.threat?.player ? fightOrFlight.threat?.armour ?? -1 : -1,
              !mustFight ? "enough armour" : (fightOrFlight.isAsStrong ? "as strong as the enemy" : "the flight costs more than the armour lasts"))
        fightPlayer = enemy.tank.player
        fightClearTick = gameState.tick
        currentPath = nil
        state = .fightingTank
    }

    /// Turns the gun to where a shell meets the enemy tank and fires, and
    /// keeps the tank between 3.5 and 5.5 tiles from it.
    func handleFightingTank(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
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
        let diff = aimAtEnemy(enemy, cmd: cmd, gameState: gameState)
        if dist > fightRange.max && abs(diff) < .pi / 4 {
            cmd.accelerate = true
        } else if dist < fightRange.min || gameState.tankspeed > 1.5 {
            cmd.decelerate = true
        }
        fireAtEnemyInLine(cmd: cmd, gameState: gameState)
    }

    /// The ticks after a hit in which a tank on a base fires back: 3 seconds. A
    /// tank that is not hit does not spend the shells that its base refills
    /// slowly.
    var defendBaseTicks: Int32 { 150 }

    /// Turns the tank on a base to the nearest enemy tank that it can shoot, so
    /// that it fires back while the base refuels it. The tank does this only
    /// for `defendBaseTicks` ticks after a hit. It stays on the base: the base
    /// gives 5 armour each 50 ticks, and a tank that leaves it gets none. Use
    /// this in a state where the tank waits on a base.
    func defendBase(cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        guard gameState.tankshells > 0, gameState.tankhasboat == 0,
              gameState.tick - lastHitTick < defendBaseTicks else { return }
        let target = world.enemyTanks
            .filter { distance($0.position, gameState.tankposition) <= kMaxRange && hasClearShot(at: $0, gameState: gameState) }
            .min { distance($0.position, gameState.tankposition) < distance($1.position, gameState.tankposition) }
        guard let enemy = target else { return }
        aimAtEnemy(enemy, cmd: cmd, gameState: gameState)
    }

    /// Turns the tank and sets the gun range to where a shell meets `enemy`.
    /// Returns the angle in radians that is left to turn.
    @discardableResult
    func aimAtEnemy(_ enemy: EnemyTank, cmd: GSRobotCommandState, gameState: GSRobotGameState) -> Float {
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
        return diff
    }

    /// Fires when a shell from the gun as it points now meets an enemy tank,
    /// and sets the gun range for the nearest enemy in reach.
    func fireAtEnemyInLine(cmd: GSRobotCommandState, gameState: GSRobotGameState) {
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

}
