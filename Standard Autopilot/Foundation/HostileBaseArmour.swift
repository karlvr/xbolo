//
//  HostileBaseArmour.swift
//  Standard Autopilot
//
//  Estimates the armour of hostile bases from what a player can see.
//

import Foundation
import BoloKit

/// Estimates the armour of each hostile base. The game does not show the
/// armour of a hostile base to a player, so the estimate comes from four
/// sources: the owner change of the base, the refill of all bases over time,
/// the shells that the tank fires at the base, and the shells that fly on
/// past the base.
///
/// A shell explodes on a hostile base only while the base has `hitDamage`
/// armour or more. A shell that the tank fired at the base and that then
/// shows beyond the base on the line of the shot shows that the base has less
/// armour than that.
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

    /// A shell that the tank fired at a hostile base. The tank sees every shell
    /// in flight but not its owner, so the estimate keeps the shots of the tank
    /// to tell its own shells from the others.
    private struct Shot {
        /// The number of the base that the tank aimed at.
        var base: Int
        var tick: Int32
        /// The position of the tank when the shell started.
        var origin: Vec2f
        /// The direction of the gun in radians.
        var angle: Float
    }

    /// The distance in tiles from the tank to the start of its shell.
    private static let shellStart: Float = 0.5
    /// The ticks after which a shell has left the range of the gun, with a
    /// margin.
    private static let shotLifetime: Int32 = 80
    /// The greatest distance in tiles between the line of a shell and the
    /// centre of the base for which the shell crosses the base tile.
    private static let passLineMargin: Float = 0.3
    /// The greatest distance in tiles before the centre of the base at which a
    /// shell counts as inside the base tile, on any line. A base that stops a
    /// shell makes it explode when it enters the tile, so the tank never sees
    /// such a shell in the tile.
    private static let passReach: Float = 0.3
    /// The greatest difference in radians between the direction of a shell
    /// and the angle of the gun when the tank fired.
    private static let passAngleMargin: Float = 0.2
    /// The greatest difference in tiles between the distance that a shell has
    /// flown and the distance that follows from the ticks since the shot.
    private static let passFlightMargin: Float = 0.6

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
    /// The shells that the tank fired at a hostile base and that may still
    /// fly.
    private var shots: [Shot] = []
    /// The number of times that a shell of the tank flew on past a hostile
    /// base, so that the estimate dropped below `hitDamage`.
    private(set) var passedShells = 0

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
            shots.append(Shot(base: number, tick: tick, origin: gameState.tankposition, angle: gameState.tankangle))
        }
        lastTankShells = gameState.tankshells
        shots.removeAll { tick &- $0.tick > Self.shotLifetime }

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

        notePassedShells(in: gameState, bases: bases)
    }

    /// Looks for a shell of the tank that flies on beyond the hostile base
    /// that the tank aimed at. A shell passes a base only when the base has
    /// less than `hitDamage` armour, so the estimate then drops to just below
    /// that.
    ///
    /// A shell counts when it started near the tank on a recorded shot, lies
    /// at the distance that it flew since that shot, flies in the direction of
    /// the gun, and has crossed the tile of the base.
    private mutating func notePassedShells(in gameState: GSRobotGameState, bases: UnsafeBufferPointer<GSRobotBase>) {
        guard !shots.isEmpty, gameState.shellscount > 0 else { return }
        let tick = gameState.tick
        let shells = UnsafeBufferPointer(start: gameState.shells, count: Int(gameState.shellscount))
        for shot in shots where shot.base < bases.count && entries[shot.base] != nil {
            let base = bases[shot.base]
            let centre = Vec2f(x: Float(base.x) + 0.5, y: Float(base.y) + 0.5)
            let expected = Self.shellStart + kShellVelocity / Float(kTicksPerSec) * Float(tick &- shot.tick)
            for shell in shells {
                let direction = Vec2f(x: cosf(shell.direction), y: -sinf(shell.direction))
                guard abs(normalizeAngle(shell.direction - shot.angle)) <= Self.passAngleMargin else { continue }
                // The distances along the line of the shell, and across it.
                func along(_ point: Vec2f) -> Float {
                    return (point.x - shell.position.x) * direction.x + (point.y - shell.position.y) * direction.y
                }
                func across(_ point: Vec2f) -> Float {
                    return abs(-(point.x - shell.position.x) * direction.y + (point.y - shell.position.y) * direction.x)
                }
                let flown = -along(shot.origin)
                guard across(shot.origin) <= Self.passLineMargin,
                      abs(flown - expected) <= Self.passFlightMargin,
                      across(centre) <= Self.passLineMargin,
                      -along(centre) >= -Self.passReach else { continue }
                notePassed(shot.base, at: tick)
                break
            }
        }
    }

    /// Records that a shell of the tank flew past the hostile base `number`.
    /// The base then has less than `hitDamage` armour.
    private mutating func notePassed(_ number: Int, at tick: Int32) {
        guard var entry = entries[number] else { return }
        let armour = refilled(entry, at: tick)
        if armour >= Self.hitDamage {
            passedShells += 1
        }
        entry.armour = min(armour, Self.hitDamage - 1)
        entry.tick = tick
        entries[number] = entry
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
