//
//  FireLines.swift
//  Standard Autopilot
//
//  The lines along which friendly pillboxes fire at enemy tanks.
//

import Foundation

/// The segment along which a live friendly pillbox fires at the enemy tank
/// that it targets. A pillbox fires at the nearest enemy tank in its range.
/// A shell hits each tank that it meets, also a tank of the pillbox's owner,
/// and it kills a builder that it passes. So the segment is dangerous for our
/// tank and our builder.
///
/// Use `WorldModel.fireLines` to get the segments that the player sees now,
/// and the `WorldModel` queries in this file to test a position or a route.
struct FireLine {
    /// The number of the pillbox.
    let pill: Int
    /// The centre of the pillbox.
    let start: Vec2f
    /// The enemy tank, or the point where a wall, forest or another
    /// pillbox stops the shells before they reach the tank.
    let end: Vec2f

    /// Returns the distance from `point` to the segment.
    func distance(to point: Vec2f) -> Float {
        return FireLine.distance(from: point, toSegment: start, end)
    }

    /// Returns the smallest distance between this segment and the segment
    /// from `a` to `b`. It is 0 when they cross.
    func distance(toSegmentFrom a: Vec2f, to b: Vec2f) -> Float {
        if FireLine.segmentsCross(start, end, a, b) { return 0 }
        return min(distance(to: a), distance(to: b),
                   FireLine.distance(from: start, toSegment: a, b),
                   FireLine.distance(from: end, toSegment: a, b))
    }

    private static func distance(from p: Vec2f, toSegment a: Vec2f, _ b: Vec2f) -> Float {
        let abx = b.x - a.x, aby = b.y - a.y
        let lengthSquared = abx * abx + aby * aby
        guard lengthSquared > 0 else { return hypotf(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * abx + (p.y - a.y) * aby) / lengthSquared))
        return hypotf(p.x - (a.x + abx * t), p.y - (a.y + aby * t))
    }

    private static func segmentsCross(_ a: Vec2f, _ b: Vec2f, _ c: Vec2f, _ d: Vec2f) -> Bool {
        func side(_ p: Vec2f, _ q: Vec2f, _ r: Vec2f) -> Float {
            return (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        let d1 = side(a, b, c), d2 = side(a, b, d), d3 = side(c, d, a), d4 = side(c, d, b)
        return d1 * d2 < 0 && d3 * d4 < 0
    }
}

extension WorldModel {

    /// The distance in tiles from a fire line within which a tank or a
    /// builder is in danger. A tank has a hit radius of about half a tile, and
    /// the target moves.
    static let fireLineHalfWidth: Float = 1.0
    /// The extra distance from a fire line that a place needs, so that a
    /// tank that waits there stays clear when the enemy tank moves a little.
    static let fireLineClearance: Float = 0.5

    /// The extra distance in tiles that a tank goes to refuel on a base that
    /// is clear of the fire lines, instead of a nearer base on one.
    static let fireLineBaseDetour: Float = 25

    /// Returns the fire lines of the live friendly pillboxes that the player
    /// sees now. A pillbox that has no enemy tank in its range has none.
    func makeFireLines() -> [FireLine] {
        var lines: [FireLine] = []
        for pill in pills where pill.ownership == .friendly && pill.armorLevel > 0 {
            let centre = pill.pos.vec2f
            let inRange = enemyTanks.filter { distance($0.position, centre) <= Self.pillRange }
            guard let target = inRange.min(by: { distance($0.position, centre) < distance($1.position, centre) }),
                  !isDeepForest(at: tilePosFromVec2f(target.position)) else { continue }
            let length = distance(centre, target.position)
            guard length > 1 else { continue }
            let dx = (target.position.x - centre.x) / length, dy = (target.position.y - centre.y) / length
            var end = target.position
            var t = kPillShellStart + 0.5
            while t < length {
                let tile = tilePosFromVec2f(Vec2f(x: centre.x + dx * t, y: centre.y + dy * t))
                if tile != pill.pos && stopsLandShell(self.tile(at: tile)) {
                    end = Vec2f(x: centre.x + dx * t, y: centre.y + dy * t)
                    break
                }
                t += 0.1
            }
            lines.append(FireLine(pill: pill.number, start: centre, end: end))
        }
        return lines
    }

    /// Returns true when the shells of a pillbox on `pill` reach a tank at
    /// `target`: no wall, forest, boat, pillbox or hostile base stops them on
    /// the way.
    func pillCanShoot(from pill: TilePos, at target: Vec2f) -> Bool {
        let length = distance(pill.vec2f, target)
        return !pillShotTiles(from: pill, to: target, maxDistance: length).contains { stopsLandShell(tile(at: $0)) }
    }

    /// Returns true when `point` is within the danger width of a fire line,
    /// plus `margin`.
    func isOnFireLine(_ point: Vec2f, margin: Float = 0) -> Bool {
        return fireLines.contains { $0.distance(to: point) < Self.fireLineHalfWidth + margin }
    }

    /// Returns true when a straight walk from `from` to `to` comes within the
    /// danger width of a fire line.
    func routeCrossesFireLine(from: Vec2f, to: Vec2f) -> Bool {
        return fireLines.contains { $0.distance(toSegmentFrom: from, to: to) < Self.fireLineHalfWidth }
    }
}
