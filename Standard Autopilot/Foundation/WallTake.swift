//
//  WallTake.swift
//  Standard Autopilot
//
//  Plans the walls that stop a pillbox's shells while the tank shoots it.
//

import Foundation

/// A plan to shoot a pillbox from behind walls: the tile where the tank
/// stands, and the walls that stop the pillbox's shells. A friendly pillbox
/// can take the place of a wall: it stops 15 shells before it is dead, a wall
/// only 5.
///
/// A pillbox aims at the centre of a tank, and its shell starts 0.5 tiles
/// from the centre of the pillbox. A wall on that line stops the shell, five
/// times before the wall is rubble. The tank does not aim at the centre of the
/// pillbox, but at a point of the pillbox tile where its own shells pass the
/// walls. Use `WorldModel.wallTake(at:near:minDistance:maxDistance:wallCount:)`
/// to make a plan, and `WorldModel.aimWindow(at:from:)` and
/// `WorldModel.wallsProtect(from:pill:)` while the tank fires.
struct WallTake {
    /// The tile where the tank stands to fire.
    let spot: TilePos
    /// The tiles of the walls that stop other pillboxes from firing at
    /// `spot`. The builder builds these first. Some can be walls already.
    let coverWalls: [TilePos]
    /// The tiles of the walls that stop the target's shells, nearest to the
    /// pillbox first. Some can be walls already.
    let walls: [TilePos]

    /// All the walls of the plan, the cover walls first.
    var allWalls: [TilePos] { coverWalls + walls }
    /// The tile out of the pillbox's range where the tank waits while the
    /// builder builds the walls. The builder can walk from it to each wall.
    let staging: TilePos
}

/// The directions in which a tank shell from one position hits a pillbox.
struct AimWindow {
    /// The direction in the middle of the window, in radians.
    let centre: Float
    /// Half the width of the window, in radians.
    let halfWidth: Float
    /// The distance from the tank to the point where the shell enters the
    /// pillbox tile, in the middle of the window.
    let entryDistance: Float
}

extension WorldModel {

    /// The step, in tiles, at which shot paths are tested. The game tests a
    /// shell every 0.14 tiles, so a smaller step is on the safe side.
    private static let shotStep: Float = 0.05

    /// The distance in tiles from a pillbox to the tile where the tank waits
    /// out of its range while the builder builds walls.
    private static let wallStagingDistance: Float = pillRange + 1.0

    /// Returns the first tile that stops a land shell from `start` in the
    /// direction `angle`, within `range` tiles, with the tiles in `walls`
    /// counted as walls. Returns nil when nothing stops the shell.
    func firstShellStop(from start: Vec2f, angle: Float, range: Float, walls: Set<TilePos> = []) -> TilePos? {
        let dx = cosf(angle), dy = -sinf(angle)
        var t: Float = 0
        var last = TilePos(x: Int.min, y: Int.min)
        while t <= range {
            let pos = tilePosFromVec2f(Vec2f(x: start.x + dx * t, y: start.y + dy * t))
            if pos != last {
                last = pos
                if walls.contains(pos) || stopsLandShell(tile(at: pos)) {
                    return pos
                }
            }
            t += Self.shotStep
        }
        return nil
    }

    /// Returns the tiles that a shell of `pill` crosses on its way to a tank
    /// at `target`, up to `maxDistance` tiles from the centre of the pillbox,
    /// in order. The tile of the pillbox itself is not in the list, because the
    /// shell passes through it. This follows pilllogic() in client.c for a tank
    /// that stands still.
    func pillShotTiles(from pill: TilePos, to target: Vec2f, maxDistance: Float) -> [TilePos] {
        let centre = pill.vec2f
        let length = distance(centre, target)
        guard length > 0.8 else { return [] }
        let dx = (target.x - centre.x) / length, dy = (target.y - centre.y) / length
        var tiles: [TilePos] = []
        var t: Float = kPillShellStart
        while t <= min(maxDistance, length) {
            let pos = tilePosFromVec2f(Vec2f(x: centre.x + dx * t, y: centre.y + dy * t))
            if tiles.last != pos && pos != pill {
                tiles.append(pos)
            }
            t += Self.shotStep
        }
        return tiles
    }

    /// Returns true when a wall or a live friendly pillbox stands on `pos`,
    /// so that the shells of a hostile pillbox stop there.
    func isShellBlock(at pos: TilePos) -> Bool {
        return isWall(at: pos) || pills.contains { $0.pos == pos && $0.ownership == .friendly && $0.armorLevel > 0 }
    }

    /// Returns true when a wall or a friendly pillbox stops the shells of
    /// `pill` at a tank at `tank`, before they reach it.
    func wallsProtect(from tank: Vec2f, pill: TilePos) -> Bool {
        return pillShotTiles(from: pill, to: tank, maxDistance: distance(pill.vec2f, tank) - 0.4)
            .contains { isShellBlock(at: $0) }
    }

    /// Returns true when the builder can put a pillbox down on `pos` as it
    /// is: swamp, crater, rubble, grass or road, and no base.
    func canPlacePill(at pos: TilePos) -> Bool {
        guard let preparation = pillPreparation(at: pos) else { return false }
        return preparation == .ready || preparation == .road
    }

    /// Returns the widest window of directions in which a tank shell from
    /// `tank` hits `pill` before anything else, with the tiles in `walls`
    /// counted as walls, or nil when there is none. A tank shell starts 0.5
    /// tiles in front of the tank.
    func aimWindow(at pill: TilePos, from tank: Vec2f, walls: Set<TilePos> = []) -> AimWindow? {
        let toCentre = angleTo(from: tank, to: pill.vec2f)
        let step: Float = 0.004
        var best: (start: Float, end: Float)?
        var runStart: Float?
        var angle = toCentre - 0.3
        while angle <= toCentre + 0.3 + step / 2 {
            let start = Vec2f(x: tank.x + cosf(angle) * 0.5, y: tank.y - sinf(angle) * 0.5)
            let hits = firstShellStop(from: start, angle: angle, range: kMaxRange - 0.5 - 0.15, walls: walls) == pill
            if hits {
                if runStart == nil { runStart = angle }
            } else if let s = runStart {
                if best == nil || angle - step - s > best!.end - best!.start { best = (s, angle - step) }
                runStart = nil
            }
            angle += step
        }
        if let s = runStart, best == nil || toCentre + 0.3 - s > best!.end - best!.start {
            best = (s, toCentre + 0.3)
        }
        guard let window = best else { return nil }
        let centre = (window.start + window.end) / 2
        // The distance to the pillbox tile along the middle of the window.
        let start = Vec2f(x: tank.x + cosf(centre) * 0.5, y: tank.y - sinf(centre) * 0.5)
        var entry: Float = 0.5
        var t: Float = 0
        while t <= kMaxRange {
            if tilePosFromVec2f(Vec2f(x: start.x + cosf(centre) * t, y: start.y - sinf(centre) * t)) == pill {
                entry = 0.5 + t
                break
            }
            t += Self.shotStep
        }
        return AimWindow(centre: centre, halfWidth: (window.end - window.start) / 2, entryDistance: entry)
    }

    /// Returns true when the builder can build a wall on `pos`.
    func canBuildWall(at pos: TilePos) -> Bool {
        switch tile(at: pos) {
        case .grassTile, .swampTile, .craterTile, .roadTile, .rubbleTile, .damagedWallTile:
            return base(at: pos) == nil
        default:
            return false
        }
    }

    /// Returns the land tile on the line from `pill` through `spot`, about
    /// `distance` tiles from the pillbox, out of the range of every hostile
    /// pillbox, or nil when there is none within a tile of that point.
    private func stagingTile(for pill: TilePos, through spot: TilePos, distance wanted: Float) -> TilePos? {
        let dx = Float(spot.x - pill.x), dy = Float(spot.y - pill.y)
        let length = max(sqrtf(dx * dx + dy * dy), 0.001)
        let ideal = Vec2f(x: pill.vec2f.x + dx / length * wanted, y: pill.vec2f.y + dy / length * wanted)
        let centre = tilePosFromVec2f(ideal)
        var best: TilePos?
        var bestDistance = Float.greatestFiniteMagnitude
        for oy in -3...3 {
            for ox in -3...3 {
                let tile = TilePos(x: centre.x + ox, y: centre.y + oy)
                guard tile.floatDistance(to: pill) > Self.pillRange + 0.6, !isWaterTile(at: tile),
                      movementCost(at: tile) != nil, pillsThreatening(tile).isEmpty else { continue }
                let d = distance(tile.vec2f, ideal)
                if d < bestDistance {
                    best = tile
                    bestDistance = d
                }
            }
        }
        return best
    }

    /// Returns a plan to shoot `pill` from behind up to `wallCount` walls, from
    /// a tile between `minDistance` and `maxDistance` from it, or nil when
    /// there is no such plan. Of the tiles where the pillbox's shells cross at
    /// least one tile that is a wall or that the builder can wall, and that
    /// the tank's own shells do not cross, the plan takes the one with the
    /// most walls, and of those the one nearest to `near`. The aim window
    /// must be at least 0.03 radians wide, so that the tank can aim inside
    /// it, and the builder must reach each wall from the waiting tile. The
    /// tile must be on the side of the pillbox that faces `near`, so that the
    /// tank does not drive past the pillbox to reach it. When other hostile
    /// pillboxes, at most `maxCovers`, can fire at the tile, the plan also
    /// walls each of them off, on its line of fire to the tile; a tile that
    /// no other pillbox reaches is better.
    func wallTake(at pill: PillInfo, near: TilePos, minDistance: Float, maxDistance: Float,
                  wallCount: Int, maxCovers: Int = 2) -> WallTake? {
        var best: (take: WallTake, score: Float)?
        let reach = Int(maxDistance.rounded(.up))
        for dy in -reach...reach {
            for dx in -reach...reach {
                let spot = TilePos(x: pill.pos.x + dx, y: pill.pos.y + dy)
                let d = spot.floatDistance(to: pill.pos)
                guard d >= minDistance && d <= maxDistance,
                      spot.floatDistance(to: near) <= pill.pos.floatDistance(to: near) + 2 else { continue }
                guard !isWaterTile(at: spot), !isForestTile(at: spot), movementCost(at: spot) != nil,
                      hasRoomBehind(spot, awayFrom: pill.pos) else { continue }
                let covering = pillsThreatening(spot).filter { $0.number != pill.number }
                guard covering.count <= maxCovers else { continue }
                let centre = spot.vec2f
                let candidates = pillShotTiles(from: pill.pos, to: centre, maxDistance: 3.6)
                    .filter { isWall(at: $0) || canBuildWall(at: $0) }
                guard let staging = stagingTile(for: pill.pos, through: spot, distance: Self.wallStagingDistance) else { continue }
                // Wall off each covering pillbox on its line of fire, on a
                // tile that the tank's own shells do not cross.
                var coverWalls: [TilePos] = []
                for other in covering {
                    let line = Set(pillLineTiles(from: other.pos, to: spot))
                    let choice = pillShotTiles(from: other.pos, to: centre, maxDistance: 3.6).first { tile in
                        line.contains(tile) && (isWall(at: tile) || (canBuildWall(at: tile) && builderCanWalk(from: staging.vec2f, to: tile)))
                            && (aimWindow(at: pill.pos, from: centre, walls: Set(coverWalls + [tile]))?.halfWidth ?? 0) >= 0.015
                    }
                    guard let wall = choice else { break }
                    coverWalls.append(wall)
                }
                guard coverWalls.count == covering.count else { continue }
                // Take walls nearest to the pillbox first, as long as the
                // tank's own shells still find a way past them.
                var walls: [TilePos] = []
                for wall in candidates where walls.count < wallCount {
                    guard isWall(at: wall) || builderCanWalk(from: staging.vec2f, to: wall) else { continue }
                    let trial = Set(coverWalls + walls + [wall])
                    if let window = aimWindow(at: pill.pos, from: centre, walls: trial), window.halfWidth >= 0.015 {
                        walls.append(wall)
                    }
                }
                guard !walls.isEmpty || !coverWalls.isEmpty else { continue }
                let score = Float(coverWalls.count) * 200 + Float(wallCount - walls.count) * 100 + spot.floatDistance(to: near)
                if best == nil || score < best!.score {
                    best = (WallTake(spot: spot, coverWalls: coverWalls, walls: walls, staging: staging), score)
                }
            }
        }
        return best?.take
    }
}
