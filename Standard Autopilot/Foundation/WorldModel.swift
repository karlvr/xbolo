//
//  WorldModel.swift
//  XBolo
//
//  Interprets the raw game state into structured, useful information.
//

import Foundation
import BoloKit

// MARK: - Tile Position

struct TilePos: Equatable, Hashable {
    let x: Int
    let y: Int

    var vec2f: Vec2f {
        return Vec2f(x: Float(x) + 0.5, y: Float(y) + 0.5)
    }

    func distance(to other: TilePos) -> Int {
        return abs(x - other.x) + abs(y - other.y)
    }

    func floatDistance(to other: TilePos) -> Float {
        let dx = Float(x - other.x)
        let dy = Float(y - other.y)
        return sqrtf(dx * dx + dy * dy)
    }
}

func tilePosFromVec2f(_ v: Vec2f) -> TilePos {
    return TilePos(x: Int(v.x), y: Int(v.y))
}

// MARK: - Base Info

struct BaseInfo {
    enum Ownership {
        case friendly
        case hostile
        case neutral
    }

    /// The number of the base in the game.
    let number: Int
    let pos: TilePos
    let ownership: Ownership
}

// MARK: - Pill Info

struct PillInfo {
    /// A neutral pillbox fires at every tank, so it is hostile.
    enum Ownership {
        case friendly
        case hostile
    }

    /// The number of the pillbox in the game.
    let number: Int
    let pos: TilePos
    let ownership: Ownership
    /// The armour as the player last saw it, 0 (dead) to 15.
    let armorLevel: Int
    /// The number of the player who owns the pillbox, or -1 when it is
    /// neutral.
    let owner: Int
}

// MARK: - Pill Spot

/// A tile where the builder can put a carried pillbox, and the work that
/// the tile needs first. The game takes a pillbox on every tile but sea, a
/// base or a mine, after at most one step.
struct PillSpot: Equatable {
    /// The work that must come before the pillbox, in the order of the
    /// effort that it takes.
    enum Preparation: Int, Comparable {
        /// A tile of swamp, crater, rubble or grass takes a pillbox as it is.
        case ready
        /// A road takes a pillbox as it is, but the pillbox then stops the
        /// tanks that drive on the road.
        case road
        /// The builder cuts forest to grass, and gets trees.
        case cutForest
        /// The builder builds a road on river, a bridge.
        case buildBridge
        /// The tank shoots a wall to rubble. The game does not let the
        /// builder put a pillbox on a damaged wall, so the wall must fall.
        case shootWall

        static func < (lhs: Preparation, rhs: Preparation) -> Bool {
            return lhs.rawValue < rhs.rawValue
        }
    }

    let tile: TilePos
    let preparation: Preparation
}

// MARK: - Enemy Tank

/// A tank of a player who is not an ally, as the player sees it now.
struct EnemyTank {
    /// The number of the player.
    let player: Int
    let position: Vec2f
    /// The velocity in tiles per second, from the tank's heading and speed.
    let velocity: Vec2f
}

// MARK: - Unknown Tile Counter

/// Counts the tiles that the player has not seen, and the land tiles that the
/// player knows, in square boxes, in constant time for each box. Make one
/// from the world model when the map may have changed.
struct UnknownTileCounter {
    private let unknownSums: [Int32]
    private let landSums: [Int32]
    private let size: Int

    init(tiles: UnsafeMutablePointer<GSTileType>?, size: Int) {
        self.size = size
        var unknown = [Int32](repeating: 0, count: (size + 1) * (size + 1))
        var land = [Int32](repeating: 0, count: (size + 1) * (size + 1))
        if let tiles = tiles {
            for y in 0..<size {
                var unknownRow: Int32 = 0
                var landRow: Int32 = 0
                for x in 0..<size {
                    let t = tiles[y * size + x]
                    if t == .unknownTile {
                        unknownRow += 1
                    } else if t != .seaTile && t != .minedSeaTile && t != .riverTile && t != .boatTile {
                        landRow += 1
                    }
                    unknown[(y + 1) * (size + 1) + x + 1] = unknown[y * (size + 1) + x + 1] + unknownRow
                    land[(y + 1) * (size + 1) + x + 1] = land[y * (size + 1) + x + 1] + landRow
                }
            }
        }
        unknownSums = unknown
        landSums = land
    }

    /// Returns the number of unknown tiles within `radius` tiles of `pos`, in
    /// a square.
    func unknown(around pos: TilePos, radius: Int) -> Int {
        return sum(unknownSums, around: pos, radius: radius)
    }

    /// Returns the number of known land tiles within `radius` tiles of `pos`,
    /// in a square.
    func knownLand(around pos: TilePos, radius: Int) -> Int {
        return sum(landSums, around: pos, radius: radius)
    }

    private func sum(_ sums: [Int32], around pos: TilePos, radius: Int) -> Int {
        let x0 = max(0, pos.x - radius), y0 = max(0, pos.y - radius)
        let x1 = min(size, pos.x + radius + 1), y1 = min(size, pos.y + radius + 1)
        guard x0 < x1, y0 < y1 else { return 0 }
        let w = size + 1
        return Int(sums[y1 * w + x1] - sums[y0 * w + x1] - sums[y1 * w + x0] + sums[y0 * w + x0])
    }
}

// MARK: - Terrain Classification

enum TerrainClass {
    case passable(cost: Float)   // Can drive through, with movement cost
    case impassable              // Walls, deep water
    case unknown                 // Fog of war
}

// MARK: - World Model

class WorldModel {
    private(set) var bases: [BaseInfo] = []
    private(set) var pills: [PillInfo] = []
    private(set) var friendlyBases: [BaseInfo] = []
    private(set) var hostileBases: [BaseInfo] = []
    private(set) var neutralBases: [BaseInfo] = []
    private(set) var hasBoat: Bool = false
    /// The tanks of players who are not allies, that the player sees now.
    private(set) var enemyTanks: [EnemyTank] = []
    /// The lines along which live friendly pillboxes fire at enemy tanks now.
    /// A tank or a builder on one is in danger.
    private(set) var fireLines: [FireLine] = []
    /// The numbers of the pillboxes that fire much faster than a calm one,
    /// because a tank hit them recently. Set this before the pathfinder
    /// runs.
    var hotPills: Set<Int> = [] {
        didSet {
            if hotPills != oldValue {
                dangerCache.removeAll(keepingCapacity: true)
                boatDangerCache.removeAll(keepingCapacity: true)
            }
        }
    }
    /// How much more a hot pillbox counts in `dangerCost` than a calm one.
    static let hotPillDangerFactor: Float = 4.0
    /// The tiles where the tank died recently. A place where the tank died
    /// once is likely to kill it again, for reasons that the danger of
    /// pillboxes does not show, so tiles near it count as dangerous.
    var deathSpots: [TilePos] = [] {
        didSet {
            if deathSpots != oldValue {
                dangerCache.removeAll(keepingCapacity: true)
                boatDangerCache.removeAll(keepingCapacity: true)
            }
        }
    }
    /// Tiles that stopped the tank although the map shows them as passable,
    /// such as a hostile base with armour or the tile of an enemy tank, and
    /// the step count at which each tile opens again. Paths do not use them.
    private(set) var blockedTiles: [TilePos: Int] = [:]

    /// Closes `tile` to paths until the step count `until`. A tile that is
    /// closed for longer stays closed for longer.
    func block(_ tile: TilePos, until: Int) {
        blockedTiles[tile] = max(blockedTiles[tile] ?? until, until)
    }

    /// Opens the blocked tiles whose time is over at the step count `now`.
    func openBlockedTiles(at now: Int) {
        if blockedTiles.contains(where: { $0.value <= now }) {
            blockedTiles = blockedTiles.filter { $0.value > now }
        }
    }

    /// Returns true when the straight line from `from` to the centre of
    /// `target` crosses a blocked tile, `target` included.
    func lineCrossesBlockedTile(from: Vec2f, to target: TilePos) -> Bool {
        guard !blockedTiles.isEmpty else { return false }
        let end = target.vec2f
        let steps = max(Int(distance(from, end) / 0.1), 1)
        for i in 0...steps {
            let t = Float(i) / Float(steps)
            let pos = tilePosFromVec2f(Vec2f(x: from.x + (end.x - from.x) * t, y: from.y + (end.y - from.y) * t))
            if blockedTiles[pos] != nil { return true }
        }
        return false
    }

    /// The danger of a tile within `deathSpotRadius` tiles of a death spot.
    static let deathSpotDanger: Float = 10.0
    static let deathSpotRadius: Float = 3.0
    /// The number of bases and pillboxes whose tiles the player has not
    /// seen. A pillbox that a tank carries does not count. While this is
    /// more than 0, exploration can find more targets.
    private(set) var unseenTargets = 0
    /// The risk that the brain takes. The owner of the world model sets it,
    /// and `armourFactor` follows it.
    var risk = RiskProfile.alone
    /// True when a player who is not an ally is in the game.
    private(set) var hasOpponents = false
    /// The numbers of the connected players who are not allies.
    private(set) var opponentPlayers: [Int] = []
    /// How much more the brain fears pillbox fire than at full armour: 1 at
    /// full armour (40), 4 at 10 armour, and at most the highest factor of
    /// `risk`.
    var armourFactor: Float {
        min(Float(kMaxArmor) / Float(max(tankArmour, 5)), risk.maxArmourFactor)
    }
    /// The armour of the tank at the last update.
    private var tankArmour: Int32 = Int32(kMaxArmor)

    private var tiles: UnsafeMutablePointer<GSTileType>?

    /// The distance in tiles at which a pillbox fires at a tank. It is also
    /// the distance that a pillbox shell flies from the pillbox.
    static let pillRange: Float = 8.5

    /// The danger of each tile that the pathfinder asked for. It stays valid
    /// while the pills and the boat do not change.
    private var dangerCache: [TilePos: Float] = [:]
    /// The danger of water tiles for a tank in a boat, as `dangerCache`.
    private var boatDangerCache: [TilePos: Float] = [:]
    /// The pills and the boat that `dangerCache` was made for.
    private var dangerSignature: [Int] = []
    private var width: Int = 0
    private var height: Int = 0

    /// Update the world model from the current game state.
    func update(from gameState: GSRobotGameState) {
        tiles = gameState.visibletiles
        width = Int(gameState.worldwidth)
        height = Int(gameState.worldheight)
        hasBoat = gameState.tankhasboat != 0
        let playerList = UnsafeBufferPointer(start: gameState.players, count: Int(gameState.playerscount))
        hasOpponents = playerList.contains { $0.connected && !$0.allied }
        opponentPlayers = playerList.indices.filter { playerList[$0].connected && !playerList[$0].allied }
        tankArmour = gameState.tankarmor

        bases.removeAll()
        pills.removeAll()
        friendlyBases.removeAll()
        hostileBases.removeAll()
        neutralBases.removeAll()

        // The lists in the game state give each base and pillbox that the
        // player has seen, with the owner as the status panels show it.
        let baseList = UnsafeBufferPointer(start: gameState.bases, count: Int(gameState.basescount))
        let pillList = UnsafeBufferPointer(start: gameState.pills, count: Int(gameState.pillscount))
        unseenTargets = baseList.filter { $0.x < 0 }.count + pillList.filter { $0.x < 0 && !$0.carried }.count
        for (number, base) in baseList.enumerated() where base.x >= 0 {
            let ownership: BaseInfo.Ownership = base.friendly ? .friendly : (base.owner < 0 ? .neutral : .hostile)
            let info = BaseInfo(number: number, pos: TilePos(x: Int(base.x), y: Int(base.y)), ownership: ownership)
            bases.append(info)
            switch ownership {
            case .friendly: friendlyBases.append(info)
            case .hostile: hostileBases.append(info)
            case .neutral: neutralBases.append(info)
            }
        }
        enemyTanks.removeAll()
        let tankList = UnsafeBufferPointer(start: gameState.tanks, count: Int(gameState.tankscount))
        let tankPlayers = UnsafeBufferPointer(start: gameState.tankplayers, count: Int(gameState.tankscount))
        let tankSpeeds = UnsafeBufferPointer(start: gameState.tankspeeds, count: Int(gameState.tankscount))
        for i in 0..<tankList.count {
            let player = Int(tankPlayers[i])
            if player < playerList.count && playerList[player].allied { continue }
            // Tank.direction rounds down, so the heading is one step higher.
            let angle = Float((Int(tankList[i].direction) + 1) & 15) * .pi / 8
            let velocity = Vec2f(x: cosf(angle) * tankSpeeds[i], y: -sinf(angle) * tankSpeeds[i])
            enemyTanks.append(EnemyTank(player: player, position: tankList[i].position, velocity: velocity))
        }
        for (number, pill) in pillList.enumerated() where pill.x >= 0 {
            pills.append(PillInfo(number: number, pos: TilePos(x: Int(pill.x), y: Int(pill.y)),
                                  ownership: pill.friendly ? .friendly : .hostile, armorLevel: Int(pill.armour),
                                  owner: Int(pill.owner)))
        }

        fireLines = makeFireLines()

        let signature = pills.flatMap { [$0.pos.x, $0.pos.y, $0.ownership == .hostile ? 1 : 0, $0.armorLevel] }
            + [hasBoat ? 1 : 0, Int(gameState.tankarmor)]
        if signature != dangerSignature {
            dangerCache.removeAll(keepingCapacity: true)
            boatDangerCache.removeAll(keepingCapacity: true)
            dangerSignature = signature
        }
    }

    /// Get the tile at a given position. Returns kUnknownTile if out of bounds.
    func tile(at pos: TilePos) -> GSTileType {
        guard let tiles = tiles,
              pos.x >= 0, pos.x < width,
              pos.y >= 0, pos.y < height else {
            return .unknownTile
        }
        return tiles[pos.y * width + pos.x]
    }

    /// Classify terrain for pathfinding purposes.
    func terrainClass(at pos: TilePos) -> TerrainClass {
        let t = tile(at: pos)
        return Self.classifyTile(t)
    }

    /// Get the movement cost for pathfinding. Returns nil if impassable.
    /// Accounts for boat status: with a boat, water is cheap but stepping
    /// onto land is penalized (loses the boat). Without a boat, water is
    /// expensive/deadly but boat tiles are attractive (pick up a boat).
    /// `inBoat` gives the boat status to plan for; the default is the tank's.
    func movementCost(at pos: TilePos, inBoat: Bool? = nil) -> Float? {
        if blockedTiles[pos] != nil { return nil }
        let t = tile(at: pos)

        if inBoat ?? hasBoat {
            switch t {
            case .riverTile, .seaTile, .minedSeaTile, .boatTile:
                return 1.0  // Boat speed = road speed (3.125 tiles/sec)
            default:
                break  // Land — penalty applied by pathfinder as transition cost
            }
        } else {
            switch t {
            case .seaTile, .minedSeaTile:
                return nil // Deadly without a boat
            case .riverTile:
                // River without a boat: very slow AND drains 1 shell + 1 mine
                // every 15 ticks (0.3s). Treat as near-impassable so the
                // pathfinder strongly avoids it.
                return 20.0
            case .boatTile:
                // Boat pickup! Make this attractive — slightly cheaper than road
                // to encourage picking up boats when the path goes near water.
                return 0.8
            default:
                break
            }
        }

        switch terrainClass(at: pos) {
        case .passable(let cost): return cost
        case .impassable: return nil
        case .unknown: return 3.0  // Moderate cost — encourage exploration
        }
    }

    /// Extra cost for tiles adjacent to slower or impassable terrain.
    /// The tank has TANKRADIUS=0.375, so its body clips into adjacent tiles.
    /// This keeps the pathfinder away from terrain edges.
    func borderCost(at pos: TilePos, inBoat: Bool? = nil) -> Float {
        let boat = inBoat ?? hasBoat
        let myCost = movementCost(at: pos, inBoat: boat) ?? 0
        if myCost == 0 { return 0 } // Impassable tile, no border cost

        var penalty: Float = 0
        for dy in -1...1 {
            for dx in -1...1 {
                if dx == 0 && dy == 0 { continue }
                let neighbor = TilePos(x: pos.x + dx, y: pos.y + dy)
                if let neighborCost = movementCost(at: neighbor, inBoat: boat) {
                    // On a boat, adjacent land is effectively a wall — losing the
                    // boat is catastrophic. Strong penalty to keep paths away from shore.
                    if boat && isWaterTile(at: pos) && !isWaterTile(at: neighbor) {
                        penalty = max(penalty, 3.0)
                    }
                    // Adjacent tile is slower — add a small fraction of the difference
                    else if neighborCost > myCost {
                        penalty = max(penalty, (neighborCost - myCost) * 0.15)
                    }
                } else if !boat && isDeepWater(at: neighbor) {
                    // Without a boat, deep water drowns the tank, and the
                    // steering can cut a corner over it. Keep paths off the
                    // coast.
                    penalty = max(penalty, 3.0)
                } else {
                    // Adjacent tile is impassable (wall) — moderate penalty
                    penalty = max(penalty, myCost * 0.25)
                }
            }
        }
        return penalty
    }

    /// Find the nearest friendly base to a position.
    /// Returns the base on `pos`, or nil when the player knows no base there.
    func base(at pos: TilePos) -> BaseInfo? {
        return bases.first { $0.pos == pos }
    }

    /// Returns the pillbox with the number `number`, or nil when the map does
    /// not show it.
    func pill(number: Int) -> PillInfo? {
        return pills.first { $0.number == number }
    }

    func nearestFriendlyBase(to pos: TilePos) -> BaseInfo? {
        return friendlyBases.min(by: { $0.pos.floatDistance(to: pos) < $1.pos.floatDistance(to: pos) })
    }

    /// Returns true when no wall stands between `pill` and `target`. Uses
    /// Bresenham-style stepping to avoid missing diagonal tiles.
    /// Returns the tiles between `pill` and `target` that the line-of-fire
    /// check of `pillsThreatening` tests, in order. A wall on one of them
    /// stops the pillbox from firing at `target`.
    func pillLineTiles(from pill: TilePos, to target: TilePos) -> [TilePos] {
        var tiles: [TilePos] = []
        var x = pill.x, y = pill.y
        let dx = abs(target.x - pill.x), dy = abs(target.y - pill.y)
        let sx = pill.x < target.x ? 1 : -1, sy = pill.y < target.y ? 1 : -1
        var err = dx - dy
        while x != target.x || y != target.y {
            let e2 = err * 2
            if e2 > -dy { err -= dy; x += sx }
            if e2 < dx { err += dx; y += sy }
            if x == target.x && y == target.y { break }
            tiles.append(TilePos(x: x, y: y))
        }
        return tiles
    }

    private func pillboxCanSee(pill: PillInfo, target: TilePos) -> Bool {
        var x = pill.pos.x
        var y = pill.pos.y
        let dx = abs(target.x - pill.pos.x)
        let dy = abs(target.y - pill.pos.y)
        let sx = pill.pos.x < target.x ? 1 : -1
        let sy = pill.pos.y < target.y ? 1 : -1
        var err = dx - dy

        while x != target.x || y != target.y {
            let e2 = err * 2
            if e2 > -dy {
                err -= dy
                x += sx
            }
            if e2 < dx {
                err += dx
                y += sy
            }
            // Don't check the target tile itself
            if x == target.x && y == target.y { break }
            let t = tile(at: TilePos(x: x, y: y))
            if t == .wallTile || t == .damagedWallTile {
                return false
            }
        }
        return true
    }

    /// Returns the nearest friendly base that no hostile pillbox fires at.
    /// A pillbox fires at a tank in its range even through walls: the walls
    /// stop its shells, but the shells wear the walls down. So a base in the
    /// range of a live hostile pillbox counts as safe only when there is no
    /// other base, and then only when walls stand in between. A base on the
    /// fire line of a friendly pillbox counts only when there is no other base
    /// within `fireLineBaseDetour` tiles more.
    /// Bases whose numbers are in `excluding` do not count.
    func nearestSafeFriendlyBase(to pos: TilePos, excluding: Set<Int> = []) -> BaseInfo? {
        let candidates = friendlyBases.filter { !excluding.contains($0.number) }
        let nearest = { (bases: [BaseInfo]) in
            bases.min(by: { $0.pos.floatDistance(to: pos) < $1.pos.floatDistance(to: pos) })
        }
        let clear = candidates.filter { pillsInRange($0.pos).isEmpty }
        if let base = nearest(clear) {
            // A base on a fire line is the second choice, unless the other
            // base is far.
            if isOnFireLine(base.pos.vec2f), let other = nearest(clear.filter { !isOnFireLine($0.pos.vec2f) }),
               other.pos.floatDistance(to: pos) <= base.pos.floatDistance(to: pos) + Self.fireLineBaseDetour {
                return other
            }
            return base
        }
        return nearest(candidates.filter { pillsThreatening($0.pos).isEmpty })
    }

    /// A friendly base that passes the safety rules for refuelling.
    struct RefuelCandidate {
        let base: BaseInfo
        /// True when a friendly pillbox fires along the base. A tank there
        /// can be hit by a pillbox of its own side, so the base ranks lower.
        let onFireLine: Bool
    }

    /// Returns the friendly bases on which a tank can refuel: the bases that
    /// no live hostile pillbox covers, or, when every base is covered, the
    /// bases that only pillboxes behind walls cover. The rules are those of
    /// `nearestSafeFriendlyBase`, but the result keeps all the bases so that
    /// a caller can rank them by other measures too. Bases whose numbers are
    /// in `excluding` do not count.
    func refuelCandidates(excluding: Set<Int> = []) -> [RefuelCandidate] {
        let candidates = friendlyBases.filter { !excluding.contains($0.number) }
        let clear = candidates.filter { pillsInRange($0.pos).isEmpty }
        let safe = clear.isEmpty ? candidates.filter { pillsThreatening($0.pos).isEmpty } : clear
        return safe.map { RefuelCandidate(base: $0, onFireLine: isOnFireLine($0.pos.vec2f)) }
    }

    /// Returns the live hostile pillboxes within `pillRange` of `pos`, with
    /// or without walls in between.
    func pillsInRange(_ pos: TilePos) -> [PillInfo] {
        return pills.filter { pill in
            pill.ownership == .hostile && pill.armorLevel > 0 && pill.pos.floatDistance(to: pos) <= Self.pillRange
        }
    }

    /// Returns the nearest passable tile that no hostile pillbox threatens
    /// and that is clear of the fire lines of friendly pillboxes, within
    /// `maxTiles` tiles of a search from `pos`, or nil when there is none.
    func nearestSafeTile(from pos: TilePos, maxTiles: Int = 600) -> TilePos? {
        var queue = [pos]
        var seen: Set<TilePos> = [pos]
        var head = 0
        while head < queue.count && head < maxTiles {
            let current = queue[head]
            head += 1
            if movementCost(at: current) != nil && pillsThreatening(current).isEmpty
                && !isOnFireLine(current.vec2f, margin: Self.fireLineClearance) {
                return current
            }
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let next = TilePos(x: current.x + dx, y: current.y + dy)
                    if !seen.contains(next) && movementCost(at: next) != nil {
                        seen.insert(next)
                        queue.append(next)
                    }
                }
            }
        }
        return nil
    }

    /// Find the nearest non-friendly base (hostile or neutral).
    func nearestTargetBase(to pos: TilePos) -> BaseInfo? {
        let targets = hostileBases + neutralBases
        return targets.min(by: { $0.pos.floatDistance(to: pos) < $1.pos.floatDistance(to: pos) })
    }

    /// Danger multiplier for tiles near hostile pillboxes. Returns 0 for safe
    /// tiles. Used as a multiplier on movement cost: slow terrain near pillboxes
    /// costs proportionally more (you're exposed longer on slow terrain).
    /// `inBoat` gives the boat status to plan for; the default is the tank's.
    func dangerCost(at pos: TilePos, inBoat: Bool? = nil) -> Float {
        let boatOnWater = (inBoat ?? hasBoat) && isWaterTile(at: pos)
        if let cached = boatOnWater ? boatDangerCache[pos] : dangerCache[pos] {
            return cached
        }
        // On a boat, one hit sinks the boat, and the tank drowns in deep water:
        // the first hit is death. On land, a damaged tank fears each hit much
        // more: it has fewer hits left, and a hit costs it more of them.
        let weight: Float = boatOnWater ? 40.0 : 2.0 * armourFactor * armourFactor
        var total: Float = 0
        for spot in deathSpots where spot.floatDistance(to: pos) <= Self.deathSpotRadius {
            total += Self.deathSpotDanger
        }
        for pill in pillsThreatening(pos) {
            let dist = pill.pos.floatDistance(to: pos)
            let heat = hotPills.contains(pill.number) ? Self.hotPillDangerFactor : 1.0
            total += weight * heat * (1.0 - dist / (Self.pillRange + 1.0))
        }
        if boatOnWater {
            boatDangerCache[pos] = total
        } else {
            dangerCache[pos] = total
        }
        return total
    }

    /// Returns the live hostile pillboxes that can fire at a tank on `pos`:
    /// within `pillRange`, with no wall in between (walls stop shells), and
    /// with the tank not hidden in deep forest. A hidden tank is never a
    /// target, at any distance. This follows pilllogic() in client.c.
    func pillsThreatening(_ pos: TilePos) -> [PillInfo] {
        guard !isDeepForest(at: pos) else { return [] }
        return pills.filter { pill in
            guard pill.ownership == .hostile, pill.armorLevel > 0 else { return false }
            let dist = pill.pos.floatDistance(to: pos)
            guard dist <= Self.pillRange else { return false }
            return pillboxCanSee(pill: pill, target: pos)
        }
    }

    /// Returns true when a shell that a tank on land fires from `from` reaches
    /// the tile `target` before it hits something. Walls, forest, boats, live
    /// pillboxes and hostile bases stop such a shell. This follows
    /// shellcollisiontest() in client.c.
    func shellPathIsClear(from: Vec2f, to target: TilePos) -> Bool {
        let end = target.vec2f
        let length = distance(from, end)
        let steps = Int(length / 0.1)
        var last = TilePos(x: -1, y: -1)
        for i in 0..<max(steps, 1) {
            let t = Float(i) / Float(max(steps, 1))
            let pos = tilePosFromVec2f(Vec2f(x: from.x + (end.x - from.x) * t, y: from.y + (end.y - from.y) * t))
            if pos == target { return true }
            if pos == last { continue }
            last = pos
            if stopsLandShell(tile(at: pos)) { return false }
        }
        return true
    }

    /// Returns true when a shell from a tank on land explodes on `tile`.
    func stopsLandShell(_ tile: GSTileType) -> Bool {
        switch tile {
        case .wallTile, .damagedWallTile, .forestTile, .minedForestTile, .boatTile, .hostileBaseTile:
            return true
        case .friendlyPill00Tile, .hostilePill00Tile:
            return false
        default:
            let raw = tile.rawValue
            return (raw > GSTileType.friendlyPill00Tile.rawValue && raw <= GSTileType.friendlyPill15Tile.rawValue)
                || (raw > GSTileType.hostilePill00Tile.rawValue && raw <= GSTileType.hostilePill15Tile.rawValue)
        }
    }

    /// Returns the land tile from which a tank coming from `near` can shoot
    /// `pill`: between `minDistance` and `maxDistance` tiles from it, with a
    /// clear line of fire, with no other pillbox that fires at the tile, and
    /// with room behind it. Of these, it is the tile nearest to the point at
    /// `maxDistance` on the side of the pillbox that faces `near`, so that the
    /// tank does not drive past the pillbox. Returns nil when there is none.
    func firingSpot(at pill: PillInfo, near: TilePos, minDistance: Float, maxDistance: Float) -> TilePos? {
        let toNear = near.floatDistance(to: pill.pos)
        guard toNear > 0 else { return nil }
        let ideal = Vec2f(x: pill.pos.vec2f.x + Float(near.x - pill.pos.x) / toNear * maxDistance,
                          y: pill.pos.vec2f.y + Float(near.y - pill.pos.y) / toNear * maxDistance)
        var best: TilePos?
        var bestScore = Float.greatestFiniteMagnitude
        let reach = Int(maxDistance.rounded(.up))
        for dy in -reach...reach {
            for dx in -reach...reach {
                let spot = TilePos(x: pill.pos.x + dx, y: pill.pos.y + dy)
                let d = spot.floatDistance(to: pill.pos)
                guard d >= minDistance && d <= maxDistance else { continue }
                let score = distance(spot.vec2f, ideal)
                guard score < bestScore else { continue }
                guard tile(at: spot) != .unknownTile, !isWaterTile(at: spot), !isForestTile(at: spot),
                      movementCost(at: spot) != nil else { continue }
                guard hasRoomBehind(spot, awayFrom: pill.pos) else { continue }
                guard pillsThreatening(spot).allSatisfy({ $0.number == pill.number }) else { continue }
                guard shellPathIsClear(from: spot.vec2f, to: pill.pos) else { continue }
                best = spot
                bestScore = score
            }
        }
        return best
    }

    /// Returns the path cost of a wall on `pos` that a tank on land shoots to
    /// rubble and then drives over, or nil when `pos` is not such a wall. A
    /// wall takes 5 shells, a damaged wall 1 to 4, at 13 ticks for each; a
    /// tile of road takes 16 ticks. The rubble is slow.
    /// A wall in the range of a live hostile pillbox is cover, and the tank
    /// stands still while it shoots, so such a wall gives nil.
    func wallBreakCost(at pos: TilePos) -> Float? {
        guard pillsThreatening(pos).isEmpty else { return nil }
        switch tile(at: pos) {
        case .wallTile:
            return 12.0
        case .damagedWallTile:
            return 9.0
        default:
            return nil
        }
    }

    /// Returns true when `pos` is a wall or a damaged wall.
    func isWall(at pos: TilePos) -> Bool {
        let t = tile(at: pos)
        return t == .wallTile || t == .damagedWallTile
    }

    /// The distances from a base, in tiles, between which the builder puts
    /// a pillbox, in the order of the search: 2 to 3 tiles from the base, so
    /// that the pillboxes of one base cover each other, and then the
    /// tiles next to the base, for a base that has no tile farther out.
    static let pillDistances: [ClosedRange<Float>] = [2...3, 1...1.5]

    /// Returns the tile next to `base` where the builder puts a carried
    /// pillbox down, with the work that the tile needs first, or nil when
    /// `base` already has `maxPills` friendly pillboxes within 4 tiles or no
    /// tile fits. The tile is 2 to 3 tiles from the base, or next to it when
    /// no tile 2 to 3 tiles away fits (`pillDistances`). A tile that takes a
    /// pillbox as it is comes first, then a road, then forest, river and
    /// wall, which need work first (`PillSpot.Preparation`). Within one
    /// kind, the tile as far as possible from the other friendly pillboxes
    /// is the best, so that the pillboxes cover the base from different
    /// sides. A pillbox stops tanks, so a tile does not count when the
    /// pillbox on it would close the way between `base` and the rest of the
    /// map (`pillKeepsWayOpen`). Give the tiles that no pillbox may use in
    /// `excluding`, the kinds of work that are possible now in `allowing`,
    /// and a cost of each tile in `cost`, which counts against its score. A
    /// tile counts only when `isAllowed` returns true for it.
    func pillPlacementSpot(around base: BaseInfo, maxPills: Int, excluding: Set<TilePos> = [],
                           allowing: Set<PillSpot.Preparation> = [.ready, .road],
                           isAllowed: (TilePos) -> Bool = { _ in true },
                           cost: (TilePos) -> Float = { _ in 0 }) -> PillSpot? {
        let friendly = pills.filter { $0.ownership == .friendly && $0.pos.floatDistance(to: base.pos) <= 4 }
        guard friendly.count < maxPills else { return nil }
        for distances in Self.pillDistances {
            var candidates: [(spot: PillSpot, score: Float)] = []
            for dy in -3...3 {
                for dx in -3...3 {
                    let tile = TilePos(x: base.pos.x + dx, y: base.pos.y + dy)
                    let d = tile.floatDistance(to: base.pos)
                    guard distances.contains(d), let preparation = pillPreparation(at: tile),
                          allowing.contains(preparation), !excluding.contains(tile), isAllowed(tile),
                          builderCanWalk(from: base.pos.vec2f, to: tile),
                          preparation != .shootWall || shellPathIsClear(from: base.pos.vec2f, to: tile) else { continue }
                    let nearest = friendly.map { $0.pos.floatDistance(to: tile) }.min() ?? 10
                    candidates.append((PillSpot(tile: tile, preparation: preparation), nearest - d * 0.1 - cost(tile)))
                }
            }
            // Equal scores keep the order of the search.
            let ordered = candidates.enumerated().sorted { a, b in
                if a.element.spot.preparation != b.element.spot.preparation {
                    return a.element.spot.preparation < b.element.spot.preparation
                }
                if a.element.score != b.element.score { return a.element.score > b.element.score }
                return a.offset < b.offset
            }
            if let best = ordered.first(where: { pillKeepsWayOpen(at: $0.element.spot.tile, around: base.pos) }) {
                return best.element.spot
            }
        }
        return nil
    }

    /// Returns the work that `pos` needs before the builder can put a
    /// pillbox on it, or nil when `pos` cannot take a pillbox at all: sea,
    /// a base, a pillbox or a mined tile. A mine kills the builder.
    func pillPreparation(at pos: TilePos) -> PillSpot.Preparation? {
        guard base(at: pos) == nil else { return nil }
        switch tile(at: pos) {
        case .grassTile, .swampTile, .craterTile, .rubbleTile:
            return PillSpot.Preparation.ready
        case .roadTile:
            return .road
        case .forestTile:
            return .cutForest
        case .riverTile:
            return .buildBridge
        case .wallTile, .damagedWallTile:
            return .shootWall
        default:
            return nil
        }
    }

    /// The distance from a base, in tiles, that a tank must be able to
    /// reach on foot for the way to the base to count as open.
    static let wayOutDistance: Float = 6

    /// Returns true when a tank on foot can walk from `anchor` to a tile at
    /// least `wayOutDistance` tiles away although a pillbox stands on
    /// `spot`, or when it could not walk there before either. Live pillboxes
    /// stop the tank as well. The tank does not walk on river, sea or walls.
    func pillKeepsWayOpen(at spot: TilePos, around anchor: TilePos) -> Bool {
        let blocked = Set(pills.filter { $0.armorLevel > 0 }.map { $0.pos }).subtracting([anchor])
        return canWalkOut(from: anchor, blocked: blocked.union([spot])) || !canWalkOut(from: anchor, blocked: blocked)
    }

    /// Returns true when a tank on foot can walk from `anchor` to a tile at
    /// least `wayOutDistance` tiles away, without it crossing the tiles in
    /// `blocked`.
    private func canWalkOut(from anchor: TilePos, blocked: Set<TilePos>) -> Bool {
        var seen: Set<TilePos> = [anchor]
        var queue = [anchor]
        var next = 0
        while next < queue.count {
            let pos = queue[next]
            next += 1
            if pos.floatDistance(to: anchor) >= Self.wayOutDistance { return true }
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let neighbour = TilePos(x: pos.x + dx, y: pos.y + dy)
                guard !seen.contains(neighbour), !blocked.contains(neighbour), canWalkOn(neighbour) else { continue }
                seen.insert(neighbour)
                queue.append(neighbour)
            }
        }
        return false
    }

    /// Returns true when a tank on foot can drive onto `pos`: any land that
    /// is not a wall, and not river.
    private func canWalkOn(_ pos: TilePos) -> Bool {
        if tile(at: pos) == .riverTile || tile(at: pos) == .boatTile { return false }
        if case .impassable = terrainClass(at: pos) { return false }
        return true
    }

    /// Returns the forest tile nearest to `pos` within `radius` tiles, or nil.
    /// The builder gets trees from forest.
    func nearestForest(to pos: TilePos, within radius: Int) -> TilePos? {
        var best: TilePos?
        var bestDistance = Float.greatestFiniteMagnitude
        for dy in -radius...radius {
            for dx in -radius...radius {
                let spot = TilePos(x: pos.x + dx, y: pos.y + dy)
                guard tile(at: spot) == .forestTile, builderCanWalk(from: pos.vec2f, to: spot) else { continue }
                let d = spot.floatDistance(to: pos)
                if d < bestDistance {
                    best = spot
                    bestDistance = d
                }
            }
        }
        return best
    }

    /// Returns the deep forest tile nearest to `pos` within `radius` tiles that
    /// a tank can drive to, and that is at least `clearance` tiles from every
    /// position in `avoiding`, or nil. A tank in deep forest is hidden from
    /// other players that are more than 3 tiles away.
    func nearestHidingTile(to pos: TilePos, within radius: Int, clearance: Float, avoiding: [Vec2f]) -> TilePos? {
        var best: TilePos?
        var bestDistance = Float.greatestFiniteMagnitude
        for dy in -radius...radius {
            for dx in -radius...radius {
                let spot = TilePos(x: pos.x + dx, y: pos.y + dy)
                let d = spot.floatDistance(to: pos)
                guard d < bestDistance, d <= Float(radius), isDeepForest(at: spot), movementCost(at: spot) != nil,
                      !avoiding.contains(where: { distance($0, spot.vec2f) < clearance }) else { continue }
                best = spot
                bestDistance = d
            }
        }
        return best
    }

    /// Returns the forest tiles within `radius` tiles of `pos`, nearest first.
    /// The builder gets trees from forest.
    func forestTiles(near pos: TilePos, within radius: Int) -> [TilePos] {
        var found: [TilePos] = []
        for dy in -radius...radius {
            for dx in -radius...radius {
                let spot = TilePos(x: pos.x + dx, y: pos.y + dy)
                if tile(at: spot) == .forestTile, spot.floatDistance(to: pos) <= Float(radius) {
                    found.append(spot)
                }
            }
        }
        return found.sorted { $0.floatDistance(to: pos) < $1.floatDistance(to: pos) }
    }

    /// Returns a map of the tiles within `radius` tiles of a forest tile, in
    /// the order of `y * kWorldWidth + x`. A path through such a tile lets
    /// the builder get trees.
    func nearForestMap(radius: Int) -> [Bool] {
        var near = [Bool](repeating: false, count: kWorldWidth * kWorldHeight)
        for y in 0..<kWorldHeight {
            for x in 0..<kWorldWidth where tile(at: TilePos(x: x, y: y)) == .forestTile {
                for ny in max(0, y - radius)...min(kWorldHeight - 1, y + radius) {
                    for nx in max(0, x - radius)...min(kWorldWidth - 1, x + radius) {
                        near[ny * kWorldWidth + nx] = true
                    }
                }
            }
        }
        return near
    }

    /// Returns the seconds that the tank saves each time it crosses `pos` on
    /// foot after the builder works on the tile with `BUILDERROAD`, or nil
    /// when the builder cannot build a road there. On forest the builder gets
    /// trees, and the tile becomes grass. A river also takes shells and mines
    /// from a tank that crosses it on foot, so a bridge counts double.
    func roadSaving(at pos: TilePos) -> Float? {
        let roadTime = 1 / kRoadMaxSpeed
        switch tile(at: pos) {
        case .riverTile:
            return 2 * (1 / kRubbleMaxSpeed - roadTime)
        case .swampTile, .craterTile, .rubbleTile:
            return 1 / kRubbleMaxSpeed - roadTime
        case .forestTile:
            return 1 / kForestMaxSpeed - 1 / kGrassMaxSpeed
        case .grassTile:
            return 1 / kGrassMaxSpeed - roadTime
        default:
            return nil
        }
    }

    /// Returns true when the builder can walk in a straight line from `from`
    /// to `target`. Walls, river, sea, live pillboxes and hostile bases stop
    /// the builder on the way. This follows buildercollision() in client.c.
    func builderCanWalk(from: Vec2f, to target: TilePos) -> Bool {
        let end = target.vec2f
        let steps = max(Int(distance(from, end) / 0.1), 1)
        for i in 0...steps {
            let t = Float(i) / Float(steps)
            let pos = tilePosFromVec2f(Vec2f(x: from.x + (end.x - from.x) * t, y: from.y + (end.y - from.y) * t))
            if pos == target { return true }
            switch tile(at: pos) {
            case .wallTile, .damagedWallTile, .riverTile, .seaTile, .minedSeaTile, .hostileBaseTile:
                return false
            case .friendlyPill00Tile, .hostilePill00Tile:
                continue
            default:
                if stopsLandShell(tile(at: pos)) && tile(at: pos) != .forestTile && tile(at: pos) != .minedForestTile
                    && tile(at: pos) != .boatTile {
                    return false
                }
            }
        }
        return true
    }

    /// Returns a counter of unknown and known land tiles for the map as it
    /// is now.
    func unknownTileCounter() -> UnknownTileCounter {
        return UnknownTileCounter(tiles: tiles, size: width)
    }

    /// Returns the river tile nearest to `near` on which the builder can
    /// build a boat that reaches the sea, and the land tile next to it where
    /// the tank waits, or nil when there is none. The river must connect to
    /// the sea by water, and the builder must reach it from the land tile.
    /// River tiles in `excluding` do not count.
    func boatBuildSite(near: TilePos, excluding: Set<TilePos> = []) -> (river: TilePos, stand: TilePos)? {
        guard let tiles = tiles else { return nil }
        var best: (river: TilePos, stand: TilePos)?
        var bestDistance = Float.greatestFiniteMagnitude
        var reachesSea: [TilePos: Bool] = [:]
        for y in 0..<height {
            for x in 0..<width where tiles[y * width + x] == .riverTile {
                let river = TilePos(x: x, y: y)
                let d = river.floatDistance(to: near)
                guard d < bestDistance, !excluding.contains(river) else { continue }
                let land = [TilePos(x: x - 1, y: y), TilePos(x: x + 1, y: y), TilePos(x: x, y: y - 1), TilePos(x: x, y: y + 1)]
                    .first { !isWaterTile(at: $0) && movementCost(at: $0, inBoat: false) != nil }
                guard let stand = land, waterReachesSea(from: river, memo: &reachesSea) else { continue }
                best = (river, stand)
                bestDistance = d
            }
        }
        return best
    }

    /// Returns true when water connects `start` to deep sea, within 4000
    /// tiles of search. `memo` keeps the answers of earlier searches.
    private func waterReachesSea(from start: TilePos, memo: inout [TilePos: Bool]) -> Bool {
        if let known = memo[start] { return known }
        var queue = [start]
        var seen: Set<TilePos> = [start]
        var head = 0
        var found = false
        while head < queue.count && head < 4000 {
            let current = queue[head]
            head += 1
            if isDeepWater(at: current) { found = true; break }
            for next in [TilePos(x: current.x - 1, y: current.y), TilePos(x: current.x + 1, y: current.y),
                         TilePos(x: current.x, y: current.y - 1), TilePos(x: current.x, y: current.y + 1)]
                where !seen.contains(next) && isWaterTile(at: next) {
                seen.insert(next)
                queue.append(next)
            }
        }
        for tile in seen where tile == start || !isDeepWater(at: tile) {
            memo[tile] = found
        }
        return found
    }

    /// Returns the boat tiles that the player knows.
    func boatTiles() -> [TilePos] {
        guard let tiles = tiles else { return [] }
        var boats: [TilePos] = []
        for y in 0..<height {
            for x in 0..<width where tiles[y * width + x] == .boatTile {
                boats.append(TilePos(x: x, y: y))
            }
        }
        return boats
    }

    /// Returns true when the 2 tiles behind `spot`, on the side away from
    /// `source`, are passable land. A hit from `source` pushes a tank back
    /// that way, and water there drowns a tank without a boat.
    func hasRoomBehind(_ spot: TilePos, awayFrom source: TilePos) -> Bool {
        let length = spot.floatDistance(to: source)
        guard length > 0 else { return false }
        let ux = Float(spot.x - source.x) / length
        let uy = Float(spot.y - source.y) / length
        for step in [Float(1), 2] {
            let behind = tilePosFromVec2f(Vec2f(x: spot.vec2f.x + ux * step, y: spot.vec2f.y + uy * step))
            if tile(at: behind) == .unknownTile || isWaterTile(at: behind) || movementCost(at: behind) == nil {
                return false
            }
        }
        return true
    }

    /// Returns the highest turn rate of the tank on `pos`, in radians per
    /// second. This follows maxturnspeed() in client.c.
    func turnRate(at pos: TilePos) -> Float {
        let t = tile(at: pos)
        if hasBoat && isWaterTile(at: pos) {
            return kRoadTurnRate
        }
        switch t {
        case .riverTile, .swampTile, .minedSwampTile, .craterTile, .minedCraterTile, .rubbleTile, .minedRubbleTile:
            return kRoadTurnRate * kRoughTurnRateFactor
        case .forestTile, .minedForestTile:
            return kRoadTurnRate / 2
        default:
            return kRoadTurnRate
        }
    }

    /// Returns true when `pos` is deep sea, which drowns a tank without a
    /// boat.
    func isDeepWater(at pos: TilePos) -> Bool {
        let t = tile(at: pos)
        return t == .seaTile || t == .minedSeaTile
    }

    /// Returns true when `pos` is water: river, sea or a boat.
    func isWaterTile(at pos: TilePos) -> Bool {
        let t = tile(at: pos)
        return t == .riverTile || t == .seaTile || t == .minedSeaTile || t == .boatTile
    }

    /// Returns true when `pos` is forest, with or without a mine.
    func isForestTile(at pos: TilePos) -> Bool {
        let t = tile(at: pos)
        return t == .forestTile || t == .minedForestTile
    }

    /// Returns true when forest hides a tank anywhere on `pos` from
    /// pillboxes: the tile and all 8 neighbours are forest. The engine hides
    /// a tank when every tile within 9/16 of a tile of its centre, on each
    /// axis, is forest. Pillbox and base tiles do not count as forest. This is
    /// the version of that rule that holds for each place on the tile.
    func isDeepForest(at pos: TilePos) -> Bool {
        guard isForestTile(at: pos) else { return false }
        for dy in -1...1 {
            for dx in -1...1 {
                if dx == 0 && dy == 0 { continue }
                if !isForestTile(at: TilePos(x: pos.x + dx, y: pos.y + dy)) {
                    return false
                }
            }
        }
        return true
    }

    /// Returns the distance from `pos` to the nearest hostile pillbox, or nil
    /// when the player knows none.
    func nearestHostilePillDistance(to pos: TilePos) -> Float? {
        let hostilePills = pills.filter { $0.ownership == .hostile }
        guard let nearest = hostilePills.min(by: { $0.pos.floatDistance(to: pos) < $1.pos.floatDistance(to: pos) }) else {
            return nil
        }
        return nearest.pos.floatDistance(to: pos)
    }

    // MARK: - Private

    /// Classify tile terrain. Costs are proportional to inverse speed from the
    /// game engine's maxspeed() function (road = 3.125 as baseline cost 1.0).
    /// Water tiles are handled separately in movementCost(at:) based on boat status.
    static func classifyTile(_ tile: GSTileType) -> TerrainClass {
        switch tile {
        // Fast terrain — road speed 3.125
        case .roadTile, .minedRoadTile:
            return .passable(cost: 1.0)
        case .boatTile:
            return .passable(cost: 1.0)
        case .friendlyBaseTile, .hostileBaseTile, .neutralBaseTile:
            return .passable(cost: 1.0)

        // Medium terrain — grass speed 2.344 → cost 1.33
        case .grassTile, .minedGrassTile:
            return .passable(cost: 1.33)

        // Slow terrain — forest speed 1.172 → cost 2.67
        case .forestTile, .minedForestTile:
            return .passable(cost: 2.67)

        // Very slow terrain — rubble speed 0.586 → cost 5.33
        case .craterTile, .minedCraterTile:
            return .passable(cost: 5.33)
        case .swampTile, .minedSwampTile:
            return .passable(cost: 5.33)
        case .rubbleTile, .minedRubbleTile:
            return .passable(cost: 5.33)

        // Water — handled dynamically in movementCost(at:) based on boat status.
        // Classify as passable here; movementCost overrides for water tiles.
        case .riverTile:
            return .passable(cost: 5.33)
        case .seaTile, .minedSeaTile:
            return .impassable

        // Impassable walls
        case .wallTile, .damagedWallTile:
            return .impassable

        // A live pillbox, friendly or hostile, stops tanks. A tank drives
        // onto a dead pillbox to pick it up.
        default:
            let raw = tile.rawValue
            if tile == .friendlyPill00Tile || tile == .hostilePill00Tile {
                return .passable(cost: 1.0)
            } else if raw >= GSTileType.friendlyPill00Tile.rawValue && raw <= GSTileType.hostilePill15Tile.rawValue {
                return .impassable
            } else if tile == .unknownTile {
                return .unknown
            }
            return .passable(cost: 2.0)
        }
    }
}
