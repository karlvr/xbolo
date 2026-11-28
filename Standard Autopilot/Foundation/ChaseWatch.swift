//
//  ChaseWatch.swift
//  Standard Autopilot
//
//  Measures how often each enemy tank hits the tank while it chases.
//

import Foundation
import BoloKit

/// The source of a hit on the player's tank, as far as the player can tell.
enum HitSource: Equatable {
    /// The tank of this player was in gun range on the line of the shell.
    case tank(player: Int)
    /// This hostile pillbox stood in its range on the line of the shell.
    case pillbox(number: Int)
    /// No visible tank or pillbox stood on the line of the shell.
    case unknown
}

/// Measures, for each enemy tank, the hits for each second that it lands
/// while it chases the player's tank, from the fall of the armour of the
/// tank and the shells that the player sees. A person who hunts a retreating
/// tank hits more often than a robot, so a rule that depends on the chase
/// reads the rate of the enemy and not a constant.
///
/// A hit is a fall of the armour by 5 while a shell ends its flight at the
/// tank, or still flies through it, because the game state lists a shell for
/// one tick after the hit. The line of that shell, followed backwards, ends at
/// the source: a visible enemy tank in gun range, or a hostile pillbox in its
/// range. A tank or a pillbox within `pointBlankDistance` fires a shell that
/// starts and ends its flight between two game states, so a hit that follows
/// no shell goes to the nearest of them. The game does not show the owner of a
/// shell, so a hit with no source on its line is `unknown` and counts for
/// nobody. The class reads only what a player sees: the armour, the shells,
/// the tanks and the pillboxes of the game state.
///
/// A chase is the time in which an enemy tank is a chaser (one of the
/// `chasers` of `update`) and the player's tank does not fight back. Each enemy tank has a
/// rate of its hits for each second of chase. The rate starts at
/// `priorRate` with the weight of `priorSeconds` seconds, so a few seconds of
/// play move it. The evidence fades with a time constant of `memorySeconds`,
/// so the rate follows a person who changes tactics. Call `update` once for
/// each game state.
struct ChaseWatch {
    /// The rate in hits for each second that the rate of an enemy tank starts
    /// from: a robot that chases lands about 0.25 hits a second in duels (2299
    /// hits in 9035 seconds of chase in 256 tournament duels).
    static let priorRate: Float = 0.25
    /// The weight of the prior rate, in seconds of chase.
    static let priorSeconds: Float = 6
    /// The time constant, in seconds, with which the evidence of a chase
    /// fades towards the prior rate.
    static let memorySeconds: Float = 180
    /// The distance in tiles from the tank within which a shell that ends its
    /// flight has hit the tank.
    static let hitDistance: Float = 1.2
    /// The distance in tiles from the end of a shell, backwards along its
    /// line, within which a tank can be its source: the range of the gun and
    /// the start of the shell, and a margin.
    static let tankReach: Float = kMaxRange + 1.5
    /// The distance in tiles from the line of a shell at which an enemy tank
    /// can still be its source. The tank moved since it fired.
    static let tankTolerance: Float = 1.3
    /// The distance in tiles from the end of a shell, backwards along its
    /// line, within which a hostile pillbox can be its source.
    static let pillboxReach: Float = WorldModel.pillRange + 0.7
    /// The distance in tiles from the line of a shell at which a hostile
    /// pillbox can still be its source.
    static let pillboxTolerance: Float = 0.7
    /// The distance in tiles from the tank within which a shell that still
    /// flies counts as the shell of a hit on the tank.
    static let passDistance: Float = 0.6
    /// The distance in tiles within which a tank or a pillbox can hit the tank
    /// with a shell that the player never sees in flight.
    static let pointBlankDistance: Float = 1.6
    /// The ticks after the end of a shell in which a fall of the armour
    /// counts as its hit.
    static let hitWindowTicks: Int32 = 3

    /// The weighted hits and seconds of chase of one enemy tank.
    private struct Record {
        var hits: Float = 0
        var seconds: Float = 0
        /// The hits and the seconds of chase in all, without the fade.
        var totalHits = 0
        var totalSeconds: Float = 0
    }

    /// A shell in flight on the last update.
    private struct FlyingShell {
        var position: Vec2f
        var direction: Float
        /// True when a hit on the tank has used this shell.
        var spent = false
    }

    /// A shell that ended its flight near the tank.
    private struct EndedShell {
        var position: Vec2f
        var direction: Float
        var tick: Int32
    }

    private var records: [Int: Record] = [:]
    private var flying: [FlyingShell] = []
    private var ended: [EndedShell] = []
    private var lastTick: Int32?
    private var lastArmour: Int32 = 0

    /// The number of hits on the tank by each kind of source, in the order of
    /// `HitSource`: tanks, pillboxes, unknown.
    private(set) var hitCounts = (tanks: 0, pillboxes: 0, unknown: 0)

    /// Returns the hits for each second of chase of the tank of `player`,
    /// with the prior as the start.
    func rate(of player: Int) -> Float {
        let record = records[player] ?? Record()
        let prior = Self.priorSeconds
        return (record.hits + Self.priorRate * prior) / (record.seconds + prior)
    }

    /// Returns how much more often the tank of `player` hits than a robot
    /// does, as a share of the rate of a robot: 0 at that rate or below, and
    /// 1 at twice that rate or above. Use it to scale the caution that the
    /// enemy earns.
    func danger(of player: Int) -> Float {
        return Self.danger(ofRate: rate(of: player))
    }

    /// Returns the danger of enemy tanks that land `rate` hits a second in
    /// all: see `danger(of:)`.
    static func danger(ofRate rate: Float) -> Float {
        return min(1, max(0, (rate - priorRate) / priorRate))
    }

    /// Returns a line of text with the hits and the seconds of chase in all
    /// for each enemy tank, for the log.
    var summary: String {
        return records.keys.sorted().map { player in
            let record = records[player]!
            return String(format: "player %d: %d hits in %.0f seconds of chase (rate now %.2f)", player, record.totalHits,
                          record.totalSeconds, rate(of: player))
        }.joined(separator: ", ")
    }

    /// Returns the seconds of chase that the tank of `player` has on record,
    /// with the fade applied.
    func chaseSeconds(of player: Int) -> Float {
        return records[player]?.seconds ?? 0
    }

    /// Returns the hits of the tank of `player` on record, with the fade
    /// applied.
    func chaseHits(of player: Int) -> Float {
        return records[player]?.hits ?? 0
    }

    /// Updates the measures for `gameState`. `enemies` are the enemy tanks in
    /// sight, `pillboxes` the hostile pillboxes that the player sees, and
    /// `chasers` the players whose tanks chase the player's tank on this
    /// tick. A tank that fights back (`fighting`) is not chased: its time and
    /// its hits do not count. Returns the source of each hit on this tick.
    @discardableResult
    mutating func update(gameState: GSRobotGameState, enemies: [EnemyTank], pillboxes: [PillInfo],
                         chasers: Set<Int>, fighting: Bool) -> [HitSource] {
        let tick = gameState.tick
        let armour = gameState.tankarmor
        defer {
            lastTick = tick
            lastArmour = armour
        }
        let shells = UnsafeBufferPointer(start: gameState.shells, count: Int(gameState.shellscount))
        guard let last = lastTick, tick == last + 1, gameState.tankalive else {
            flying = shells.map { FlyingShell(position: $0.position, direction: $0.direction) }
            ended = []
            return []
        }
        trackShells(shells, tankPosition: gameState.tankposition, tick: tick)
        let fade = expf(-1 / (Self.memorySeconds * Float(kTicksPerSec)))
        for player in records.keys {
            records[player]!.hits *= fade
            records[player]!.seconds *= fade
        }
        if !fighting {
            for player in chasers {
                records[player, default: Record()].seconds += 1 / Float(kTicksPerSec)
                records[player]!.totalSeconds += 1 / Float(kTicksPerSec)
            }
        }
        var sources: [HitSource] = []
        let hits = Int((lastArmour - armour) / 5)
        for _ in 0..<max(hits, 0) {
            let source: HitSource
            if let shell = takeShell(nearestTo: gameState.tankposition) {
                source = self.source(of: shell, enemies: enemies, pillboxes: pillboxes)
            } else if hits == 1 {
                source = pointBlankSource(at: gameState.tankposition, enemies: enemies, pillboxes: pillboxes)
            } else {
                // A fall of more than 5 armour in one tick is a mine, or two
                // shells at once.
                source = .unknown
            }
            sources.append(source)
            switch source {
            case .tank(let player):
                hitCounts.tanks += 1
                if !fighting {
                    records[player, default: Record()].hits += 1
                    records[player]!.totalHits += 1
                }
            case .pillbox:
                hitCounts.pillboxes += 1
            case .unknown:
                hitCounts.unknown += 1
            }
        }
        return sources
    }

    /// Matches the shells of this tick to the shells of the last tick, and
    /// keeps each shell that ended its flight near the tank.
    private mutating func trackShells(_ shells: UnsafeBufferPointer<Shell>, tankPosition: Vec2f, tick: Int32) {
        var seen = [Bool](repeating: false, count: shells.count)
        var next: [FlyingShell] = []
        let perTick = kShellVelocity / Float(kTicksPerSec)
        for old in flying {
            let expected = Vec2f(x: old.position.x + cosf(old.direction) * perTick,
                                 y: old.position.y - sinf(old.direction) * perTick)
            if let index = shells.indices.first(where: { !seen[$0] && distance(shells[$0].position, expected) < 0.06 }) {
                seen[index] = true
                next.append(FlyingShell(position: shells[index].position, direction: old.direction, spent: old.spent))
            } else if !old.spent, distance(expected, tankPosition) <= Self.hitDistance {
                ended.append(EndedShell(position: expected, direction: old.direction, tick: tick))
            }
        }
        for index in shells.indices where !seen[index] {
            next.append(FlyingShell(position: shells[index].position, direction: shells[index].direction))
        }
        flying = next
        ended.removeAll { tick - $0.tick > Self.hitWindowTicks }
    }

    /// Takes the shell that hit the tank: the nearest shell that ended its
    /// flight near the tank, or a shell that still flies through it, because
    /// the game state lists a shell for a tick after the hit. Returns nil when
    /// the player saw no such shell.
    private mutating func takeShell(nearestTo position: Vec2f) -> EndedShell? {
        let endedIndex = ended.indices.min { distance(ended[$0].position, position) < distance(ended[$1].position, position) }
        let flyingIndex = flying.indices.filter { !flying[$0].spent && distance(flying[$0].position, position) <= Self.passDistance }
            .min { distance(flying[$0].position, position) < distance(flying[$1].position, position) }
        if let index = flyingIndex,
           endedIndex.map({ distance(flying[index].position, position) <= distance(ended[$0].position, position) }) ?? true {
            flying[index].spent = true
            return EndedShell(position: flying[index].position, direction: flying[index].direction, tick: 0)
        }
        return endedIndex.map { ended.remove(at: $0) }
    }

    /// Returns the source of a hit for which the player saw no shell. A tank
    /// or a pillbox that stands within `pointBlankDistance` fires a shell that
    /// starts and ends its flight between two game states.
    private func pointBlankSource(at position: Vec2f, enemies: [EnemyTank], pillboxes: [PillInfo]) -> HitSource {
        var best: (source: HitSource, distance: Float)?
        for enemy in enemies {
            let d = distance(enemy.position, position)
            if d <= Self.pointBlankDistance, d < (best?.distance ?? .infinity) { best = (.tank(player: enemy.player), d) }
        }
        for pill in pillboxes where pill.ownership == .hostile && pill.armorLevel > 0 {
            let d = distance(pill.pos.vec2f, position)
            if d <= Self.pointBlankDistance, d < (best?.distance ?? .infinity) { best = (.pillbox(number: pill.number), d) }
        }
        return best?.source ?? .unknown
    }

    /// Returns the source on the line of `shell`, followed backwards: the
    /// tank or the pillbox that fits the line best, relative to its
    /// tolerance.
    private func source(of shell: EndedShell, enemies: [EnemyTank], pillboxes: [PillInfo]) -> HitSource {
        let forward = Vec2f(x: cosf(shell.direction), y: -sinf(shell.direction))
        /// Returns how far `point` lies behind the shell and off its line.
        func place(of point: Vec2f) -> (behind: Float, off: Float) {
            let dx = point.x - shell.position.x
            let dy = point.y - shell.position.y
            return (-(dx * forward.x + dy * forward.y), abs(dx * forward.y - dy * forward.x))
        }
        var best: (source: HitSource, fit: Float)?
        for enemy in enemies {
            let spot = place(of: enemy.position)
            let fit = spot.off / Self.tankTolerance
            if spot.behind >= -0.5, spot.behind <= Self.tankReach, fit <= 1, fit < (best?.fit ?? .infinity) {
                best = (.tank(player: enemy.player), fit)
            }
        }
        for pill in pillboxes where pill.ownership == .hostile && pill.armorLevel > 0 {
            let spot = place(of: pill.pos.vec2f)
            let fit = spot.off / Self.pillboxTolerance
            if spot.behind >= 0, spot.behind <= Self.pillboxReach, fit <= 1, fit < (best?.fit ?? .infinity) {
                best = (.pillbox(number: pill.number), fit)
            }
        }
        return best?.source ?? .unknown
    }
}
