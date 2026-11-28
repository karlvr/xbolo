//
//  Navigation.swift
//  XBolo
//
//  A* pathfinding across the XBolo tile map.
//

import Foundation
import BoloKit

// MARK: - Path Result

struct PathResult {
    let waypoints: [TilePos]
    let totalCost: Float

    var isEmpty: Bool { waypoints.isEmpty }

    /// Get the next waypoint to navigate toward (skips current tile).
    func nextWaypoint(from currentTile: TilePos) -> TilePos? {
        // Find first waypoint that isn't our current tile
        for wp in waypoints {
            if wp != currentTile {
                return wp
            }
        }
        return nil
    }
}

// MARK: - A* Pathfinder

/// The number of nodes in one layer of the search: one for each tile.
private let kLayerSize = kWorldWidth * kWorldHeight

/// The state of each node in one A* search. A node is a tile on foot, at
/// y * kWorldWidth + x, or the same tile in a boat, at kLayerSize more. It
/// stays allocated between searches. A value belongs to the current search
/// only when its stamp equals `generation`, so a new search does not clear it.
private struct SearchGrid {
    var gScore = [Float](repeating: .infinity, count: 2 * kLayerSize)
    var cameFrom = [Int32](repeating: -1, count: 2 * kLayerSize)
    var openStamp = [UInt32](repeating: 0, count: 2 * kLayerSize)
    var closedStamp = [UInt32](repeating: 0, count: 2 * kLayerSize)
    var generation: UInt32 = 0

    /// Starts a new search.
    mutating func begin() {
        generation &+= 1
        if generation == 0 {
            // The stamps wrapped around: clear them once.
            openStamp = [UInt32](repeating: 0, count: openStamp.count)
            closedStamp = [UInt32](repeating: 0, count: closedStamp.count)
            generation = 1
        }
    }

    func g(_ i: Int) -> Float {
        return openStamp[i] == generation ? gScore[i] : .infinity
    }

    mutating func set(_ i: Int, g: Float, from: Int) {
        gScore[i] = g
        cameFrom[i] = Int32(from)
        openStamp[i] = generation
    }

    func isClosed(_ i: Int) -> Bool {
        return closedStamp[i] == generation
    }

    mutating func close(_ i: Int) {
        closedStamp[i] = generation
    }
}

class Pathfinder {
    private let world: WorldModel
    private var grid = SearchGrid()
    /// The extra cost of a landing from the sea, which loses the boat.
    static let boatLossCost: Float = 5
    /// The cost of boarding a boat.
    static let boardingCost: Float = 10

    /// The tiles that cost less to cross, in the order of `y * kWorldWidth + x`,
    /// or nil for none. A path that has a choice then leads past them.
    var discountedTiles: [Bool]?
    /// The factor of the cost of a tile in `discountedTiles`.
    static let discountFactor: Float = 0.5

    /// An enemy tank that a path keeps away from.
    struct TankAvoidance {
        let position: Vec2f
        /// The share of the full cost that the tank adds, from 0 to 1.
        let weight: Float
    }

    /// The enemy tanks that the path keeps away from. A tank that drives within
    /// `tankDangerRange` tiles of an enemy tank is in reach of its gun and takes
    /// hits, so the cost of a tile grows towards the enemy.
    var tankThreats: [TankAvoidance] = []
    /// The distance in tiles within which an enemy tank adds to the cost of a
    /// tile.
    static let tankDangerRange: Float = 9
    /// The danger of a tile next to an enemy tank, like the weight of a hot
    /// pillbox for a damaged tank.
    static let tankDangerWeight: Float = 8

    /// Returns the danger of `pos` from the enemy tanks of `tankThreats`.
    private func tankDanger(at pos: TilePos) -> Float {
        var total: Float = 0
        for threat in tankThreats {
            let d = distance(pos.vec2f, threat.position)
            if d < Self.tankDangerRange {
                total += threat.weight * Self.tankDangerWeight * (1 - d / Self.tankDangerRange)
            }
        }
        return total
    }

    init(world: WorldModel) {
        self.world = world
    }

    /// Find a path from start to goal using A*.
    /// Returns nil if no path exists. With `breakWalls`, the path can go
    /// through walls that the tank shoots to rubble on the way, at the cost
    /// of `WorldModel.wallBreakCost(at:)`. With `allowBoats` false, the path
    /// does not board a boat.
    func findPath(from start: TilePos, to goal: TilePos, breakWalls: Bool = false, allowBoats: Bool = true,
                  maxIterations: Int = kWorldWidth * kWorldHeight) -> PathResult? {
        // Quick check: if goal is impassable, try adjacent tiles
        if world.movementCost(at: goal) == nil {
            // Try to path to an adjacent passable tile
            if let alternate = nearestPassableNeighbor(of: goal) {
                return findPathInternal(from: start, to: alternate, breakWalls: breakWalls, allowBoats: allowBoats,
                                        maxIterations: maxIterations)
            }
            return nil
        }
        return findPathInternal(from: start, to: goal, breakWalls: breakWalls, allowBoats: allowBoats,
                                maxIterations: maxIterations)
    }

    /// Searches nodes of two layers: a tile on foot and a tile in a boat. On
    /// foot, the tank boards a boat on a boat tile. In a boat, the tank
    /// crosses water, and leaves the boat when it drives onto land. So a path
    /// can lead back to a boat that the tank left on a shore, and then across
    /// the sea.
    private func findPathInternal(from start: TilePos, to goal: TilePos, breakWalls: Bool, allowBoats: Bool,
                                  maxIterations: Int) -> PathResult? {
        if start == goal {
            return PathResult(waypoints: [start], totalCost: 0)
        }

        grid.begin()
        let width = kWorldWidth
        let startIndex = start.y * width + start.x + (world.hasBoat ? kLayerSize : 0)
        let goalTileIndex = goal.y * width + goal.x

        var openSet = BinaryHeap<AStarNode>()
        grid.set(startIndex, g: 0, from: -1)
        openSet.insert(AStarNode(index: Int32(startIndex), f: heuristic(start, goal), g: 0))

        var iterations = 0

        while let current = openSet.extractMin() {
            let currentIndex = Int(current.index)
            let inBoat = currentIndex >= kLayerSize
            let currentTileIndex = currentIndex % kLayerSize
            if currentTileIndex == goalTileIndex {
                return reconstructPath(to: currentIndex)
            }

            if grid.isClosed(currentIndex) { continue }
            grid.close(currentIndex)

            iterations += 1
            if iterations > maxIterations { return nil }

            let currentPos = TilePos(x: currentTileIndex % width, y: currentTileIndex / width)
            let currentIsWater = world.isWaterTile(at: currentPos)

            for dy in -1...1 {
                for dx in -1...1 {
                    if dx == 0 && dy == 0 { continue }
                    let nx = currentPos.x + dx
                    let ny = currentPos.y + dy
                    guard nx >= 0, nx < kWorldWidth, ny >= 0, ny < kWorldHeight else { continue }
                    let neighbor = TilePos(x: nx, y: ny)
                    let neighborIsWater = world.isWaterTile(at: neighbor)
                    // A boat stays in the boat on water, and the tank leaves
                    // it on land. On foot, the tank boards a boat tile.
                    let nextInBoat = inBoat ? neighborIsWater : (allowBoats && world.tile(at: neighbor) == .boatTile)
                    let neighborIndex = ny * width + nx + (nextInBoat ? kLayerSize : 0)
                    if grid.isClosed(neighborIndex) { continue }

                    let isDiagonal = dx != 0 && dy != 0
                    // A wall to break is entered straight and on foot, so
                    // that the tank can shoot it from the tile before.
                    guard let cost = world.movementCost(at: neighbor, inBoat: inBoat && neighborIsWater)
                        ?? (breakWalls && !inBoat && !isDiagonal ? world.wallBreakCost(at: neighbor) : nil) else { continue }

                    // For diagonal movement, both adjacent cardinal tiles must be
                    // passable to prevent cutting corners through walls.
                    if isDiagonal
                        && (world.movementCost(at: TilePos(x: nx, y: currentPos.y), inBoat: inBoat) == nil
                            || world.movementCost(at: TilePos(x: currentPos.x, y: ny), inBoat: inBoat) == nil) {
                        continue
                    }

                    // Diagonal movement costs sqrt(2) * tile cost.
                    // Danger and border are multipliers: slow terrain near a pillbox
                    // costs proportionally more (you're exposed longer). This avoids
                    // distorting paths onto worse terrain just to avoid pillboxes.
                    var baseCost = isDiagonal ? cost * 1.414 : cost
                    if let discounted = discountedTiles, discounted[ny * width + nx] {
                        baseCost *= Self.discountFactor
                    }
                    let dangerMult = 1.0 + world.dangerCost(at: neighbor, inBoat: nextInBoat)
                        + (tankThreats.isEmpty ? 0 : tankDanger(at: neighbor))
                    let borderAdd = world.borderCost(at: neighbor, inBoat: nextInBoat)

                    // Penalty for stepping from water to land when on a boat.
                    // Scales with destination terrain cost: exiting onto road (1.0)
                    // is much cheaper than exiting onto grass (1.33) or swamp (5.33).
                    // This makes the pathfinder prefer boat exit points near roads.
                    var transitionCost: Float = 0
                    if !inBoat && nextInBoat {
                        // Boarding takes time, and a boat is open to fire.
                        transitionCost = Self.boardingCost
                    }
                    if inBoat && currentIsWater && !neighborIsWater {
                        transitionCost = 10.0 + cost * 15.0
                        // The game keeps the boat on a river tile when the
                        // tank lands from it, and loses it on the sea. A
                        // boat takes the tank to other islands later.
                        if world.isDeepWater(at: currentPos) {
                            transitionCost += Self.boatLossCost
                        }
                    }

                    let moveCost = baseCost * dangerMult + borderAdd + transitionCost
                    let tentativeG = current.g + moveCost

                    if tentativeG < grid.g(neighborIndex) {
                        grid.set(neighborIndex, g: tentativeG, from: currentIndex)
                        let f = tentativeG + heuristic(neighbor, goal)
                        openSet.insert(AStarNode(index: Int32(neighborIndex), f: f, g: tentativeG))
                    }
                }
            }
        }

        return nil // No path found
    }

    private func heuristic(_ a: TilePos, _ b: TilePos) -> Float {
        // Octile distance heuristic (allows diagonal movement)
        let dx = Float(abs(a.x - b.x))
        let dy = Float(abs(a.y - b.y))
        return max(dx, dy) + 0.414 * min(dx, dy)
    }

    private func nearestPassableNeighbor(of pos: TilePos) -> TilePos? {
        let cardinals = [
            TilePos(x: pos.x, y: pos.y - 1),
            TilePos(x: pos.x + 1, y: pos.y),
            TilePos(x: pos.x, y: pos.y + 1),
            TilePos(x: pos.x - 1, y: pos.y),
        ]
        return cardinals.first(where: {
            $0.x >= 0 && $0.x < kWorldWidth && $0.y >= 0 && $0.y < kWorldHeight
            && world.movementCost(at: $0) != nil
        })
    }

    private func reconstructPath(to goalIndex: Int) -> PathResult {
        var path: [TilePos] = []
        var index = goalIndex
        while index >= 0 {
            let tileIndex = index % kLayerSize
            path.append(TilePos(x: tileIndex % kWorldWidth, y: tileIndex / kWorldWidth))
            index = Int(grid.cameFrom[index])
        }
        path.reverse()
        return PathResult(waypoints: path, totalCost: grid.g(goalIndex))
    }
}

// MARK: - A* Node

private struct AStarNode: Comparable {
    let index: Int32
    let f: Float
    let g: Float

    static func < (lhs: AStarNode, rhs: AStarNode) -> Bool {
        return lhs.f < rhs.f
    }

    static func == (lhs: AStarNode, rhs: AStarNode) -> Bool {
        return lhs.index == rhs.index && lhs.f == rhs.f
    }
}

// MARK: - Binary Heap (Min-Heap)

struct BinaryHeap<T: Comparable> {
    private var storage: [T] = []

    var isEmpty: Bool { storage.isEmpty }

    mutating func insert(_ element: T) {
        storage.append(element)
        siftUp(storage.count - 1)
    }

    mutating func extractMin() -> T? {
        guard !storage.isEmpty else { return nil }
        if storage.count == 1 { return storage.removeLast() }
        let min = storage[0]
        storage[0] = storage.removeLast()
        siftDown(0)
        return min
    }

    private mutating func siftUp(_ index: Int) {
        var i = index
        while i > 0 {
            let parent = (i - 1) / 2
            if storage[i] < storage[parent] {
                storage.swapAt(i, parent)
                i = parent
            } else {
                break
            }
        }
    }

    private mutating func siftDown(_ index: Int) {
        var i = index
        let count = storage.count
        while true {
            let left = 2 * i + 1
            let right = 2 * i + 2
            var smallest = i
            if left < count && storage[left] < storage[smallest] { smallest = left }
            if right < count && storage[right] < storage[smallest] { smallest = right }
            if smallest == i { break }
            storage.swapAt(i, smallest)
            i = smallest
        }
    }
}
