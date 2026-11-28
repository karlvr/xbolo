//
//  NeuralFightController.swift
//  Standard Autopilot
//
//  A fight controller that a small learned network drives, on top of the
//  classical fight controller.
//

import Foundation
import BoloKit

/// A small feed-forward network with one hidden layer of `tanh` units and
/// linear outputs.
///
/// The parameters are one flat array, in this order: the weights of the
/// hidden layer (one row of `inputs` values for each hidden unit), the biases
/// of the hidden layer, the weights of the output layer (one row of `hidden`
/// values for each output), and the biases of the output layer. A search can
/// then change all parameters as one vector.
struct FightNetwork {
    let inputs: Int
    let hidden: Int
    let outputs: Int
    let parameters: [Float]

    /// Returns the number of parameters of a network of this shape.
    static func parameterCount(inputs: Int, hidden: Int, outputs: Int) -> Int {
        return hidden * inputs + hidden + outputs * hidden + outputs
    }

    /// Makes a network, or returns nil when the number of `parameters` does
    /// not fit the shape.
    init?(inputs: Int, hidden: Int, outputs: Int, parameters: [Float]) {
        guard inputs > 0, hidden > 0, outputs > 0,
              parameters.count == Self.parameterCount(inputs: inputs, hidden: hidden, outputs: outputs) else { return nil }
        self.inputs = inputs
        self.hidden = hidden
        self.outputs = outputs
        self.parameters = parameters
    }

    /// Makes a network from a JSON object with the numbers `inputs`, `hidden`
    /// and `outputs` and the array `parameters`, or returns nil when the data
    /// is not such an object or the parameters do not fit the shape.
    init?(json data: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let inputs = object["inputs"] as? Int, let hidden = object["hidden"] as? Int,
              let outputs = object["outputs"] as? Int, let values = object["parameters"] as? [Double] else { return nil }
        self.init(inputs: inputs, hidden: hidden, outputs: outputs, parameters: values.map { Float($0) })
    }

    /// Returns the outputs for the input values `x`, which must have
    /// `inputs` elements.
    func evaluate(_ x: [Float]) -> [Float] {
        precondition(x.count == inputs, "The fight network needs \(inputs) inputs")
        var activations = [Float](repeating: 0, count: hidden)
        var result = [Float](repeating: 0, count: outputs)
        parameters.withUnsafeBufferPointer { p in
            let hiddenBiases = hidden * inputs
            for j in 0..<hidden {
                var sum = p[hiddenBiases + j]
                let row = j * inputs
                for i in 0..<inputs { sum += p[row + i] * x[i] }
                activations[j] = tanhf(sum)
            }
            let outputWeights = hiddenBiases + hidden
            let outputBiases = outputWeights + outputs * hidden
            for k in 0..<outputs {
                var sum = p[outputBiases + k]
                let row = outputWeights + k * hidden
                for j in 0..<hidden { sum += p[row + j] * activations[j] }
                result[k] = sum
            }
        }
        return result
    }
}

/// The keys of a fight as four choices: the turn, the drive, the gun range
/// and the shot. The network of `NeuralFightController` gives one score to
/// each option, and the option with the highest score of each choice wins.
struct FightChoice: Equatable {
    enum Turn: Int, CaseIterable { case left, straight, right }
    enum Drive: Int, CaseIterable { case accelerate, keep, brake }
    enum Gun: Int, CaseIterable { case up, keep, down }

    var turn: Turn
    var drive: Drive
    var gun: Gun
    /// True when the tank fires.
    var fire: Bool

    /// The number of options of all choices together: the number of scores.
    static let optionCount = Turn.allCases.count + Drive.allCases.count + Gun.allCases.count + 2

    /// Makes the choice of the keys of `action`. Two opposite keys together
    /// count as neither key.
    init(_ action: FightAction) {
        turn = action.left == action.right ? .straight : (action.left ? .left : .right)
        drive = action.accelerate == action.decelerate ? .keep : (action.accelerate ? .accelerate : .brake)
        gun = action.gunUp == action.gunDown ? .keep : (action.gunUp ? .up : .down)
        fire = action.fire
    }

    /// Makes the choice with the highest score of each choice. `scores` has
    /// `optionCount` elements: the turn, the drive, the gun and then the shot
    /// (no, yes), each option in the order of its cases.
    init(scores: [Float]) {
        precondition(scores.count == Self.optionCount)
        func best(_ range: Range<Int>) -> Int {
            return range.max { scores[$0] < scores[$1] }! - range.lowerBound
        }
        turn = Turn(rawValue: best(0..<3))!
        drive = Drive(rawValue: best(3..<6))!
        gun = Gun(rawValue: best(6..<9))!
        fire = best(9..<11) == 1
    }

    /// The scores in which each option of this choice has 1 and each other
    /// option 0, in the order of `init(scores:)`.
    var oneHot: [Float] {
        var result = [Float](repeating: 0, count: Self.optionCount)
        result[turn.rawValue] = 1
        result[3 + drive.rawValue] = 1
        result[6 + gun.rawValue] = 1
        result[fire ? 10 : 9] = 1
        return result
    }

    /// The keys of this choice.
    var action: FightAction {
        return FightAction(accelerate: drive == .accelerate, decelerate: drive == .brake,
                           left: turn == .left, right: turn == .right,
                           gunUp: gun == .up, gunDown: gun == .down, fire: fire)
    }
}

/// The input values of the fight network on one tick: what the player sees of
/// the fight, from the side of the own tank, and the keys that the classical
/// controller chooses. Most values lie between -1 and 1.
enum FightFeatures {
    /// The seconds within which an incoming shell counts.
    static let shellHorizon: Float = 1.5
    /// The number of incoming shells in the inputs, the nearest in time first.
    static let shellSlots = 2
    /// The number of values for each incoming shell.
    static let valuesPerShell = 7
    /// The number of input values.
    static let count = 18 + shellSlots * valuesPerShell + FightChoice.optionCount

    /// Returns the input values for `situation`, with `classical`, the choice
    /// of the classical controller.
    static func make(_ situation: FightSituation, classical: FightChoice, aiming: AimingController) -> [Float] {
        let tank = situation.tank
        let enemy = situation.target
        var x: [Float] = []
        x.reserveCapacity(count)
        let forward = Vec2f(x: cosf(tank.angle), y: -sinf(tank.angle))
        let left = Vec2f(x: -sinf(tank.angle), y: -cosf(tank.angle))
        func dot(_ a: Vec2f, _ b: Vec2f) -> Float { a.x * b.x + a.y * b.y }
        func clamp(_ v: Float) -> Float { max(-1, min(1, v)) }

        // The enemy: distance, bearing, and velocity in the frame of the tank.
        let dist = distance(tank.position, enemy.position)
        let bearing = normalizeAngle(angleTo(from: tank.position, to: enemy.position) - tank.angle)
        x += [clamp(dist / kMaxRange), sinf(bearing), cosf(bearing),
              clamp(dot(enemy.velocity, forward) / 3), clamp(dot(enemy.velocity, left) / 3)]

        // The own tank.
        x += [clamp(tank.speed / 3), clamp(tank.gunRange / kMaxRange), tank.gunReady ? 1 : 0,
              clamp(Float(tank.armour) / 40), clamp(Float(tank.shells) / 40)]

        // The shot: the error of the gun against the meeting point, in units
        // of the hit angle too, the distance of the meeting point and whether
        // the terrain lets the shell through.
        if let solution = aiming.lead(from: tank.position, target: enemy.position, velocity: enemy.velocity) {
            let error = normalizeAngle(solution.angle - tank.angle)
            let tolerance = aiming.tankHitTolerance(solution)
            let meet = Vec2f(x: tank.position.x + cosf(solution.angle) * solution.distance,
                             y: tank.position.y - sinf(solution.angle) * solution.distance)
            x += [1, sinf(error), cosf(error), max(-3, min(3, error / tolerance)) / 3,
                  clamp(solution.distance / kMaxRange), situation.shellPathIsClear(tank.position, meet) ? 1 : 0,
                  clamp((tank.gunRange - solution.distance) / 2)]
        } else {
            x += [0, 0, 1, 0, 1, 0, 0]
        }
        x.append(clamp(Float(situation.enemies.count - 1) / 3))

        // The incoming shells, the nearest in time first.
        let tankVelocity = Vec2f(x: forward.x * tank.speed, y: forward.y * tank.speed)
        var incoming: [(time: Float, values: [Float])] = []
        for shell in situation.shells {
            let velocity = Vec2f(x: cosf(shell.direction) * kShellVelocity - tankVelocity.x,
                                 y: -sinf(shell.direction) * kShellVelocity - tankVelocity.y)
            let offset = Vec2f(x: shell.position.x - tank.position.x, y: shell.position.y - tank.position.y)
            let speedSquared = dot(velocity, velocity)
            guard speedSquared > 0 else { continue }
            let time = -dot(offset, velocity) / speedSquared
            guard time > 0, time <= shellHorizon else { continue }
            let miss = Vec2f(x: offset.x + velocity.x * time, y: offset.y + velocity.y * time)
            let shellBearing = normalizeAngle(angleTo(from: tank.position, to: shell.position) - tank.angle)
            let course = normalizeAngle(shell.direction - tank.angle)
            incoming.append((time, [1, time / shellHorizon, clamp(sqrtf(dot(miss, miss)) / 2),
                                    sinf(shellBearing), cosf(shellBearing), sinf(course), cosf(course)]))
        }
        incoming.sort { $0.time < $1.time }
        for slot in 0..<shellSlots {
            x += slot < incoming.count ? incoming[slot].values : [Float](repeating: 0, count: valuesPerShell)
        }

        x += classical.oneHot
        assert(x.count == count)
        return x
    }
}

/// A `FightController` that a small learned network drives.
///
/// The network reads `FightFeatures` and gives a score to each option of a
/// `FightChoice`. The choice of the classical controller adds
/// `classicalWeight` to the score of its options, so a network whose outputs
/// are all 0 presses the same keys as the classical controller. A search
/// can then start from the classical controller and keep what it does well.
struct NeuralFightController: FightController {
    /// The score that the choice of the classical controller adds to its options.
    static let classicalWeight: Float = 1

    let network: FightNetwork
    private let classical: ClassicalFightController
    private let aiming = AimingController()

    /// Makes a controller, or returns nil when `network` does not have
    /// `FightFeatures.count` inputs and `FightChoice.optionCount` outputs.
    init?(network: FightNetwork, classical: ClassicalFightController = ClassicalFightController()) {
        guard network.inputs == FightFeatures.count, network.outputs == FightChoice.optionCount else { return nil }
        self.network = network
        self.classical = classical
    }

    func act(on situation: FightSituation) -> FightAction {
        let classicalChoice = FightChoice(classical.act(on: situation))
        let x = FightFeatures.make(situation, classical: classicalChoice, aiming: aiming)
        var scores = network.evaluate(x)
        for (k, value) in classicalChoice.oneHot.enumerated() {
            scores[k] += Self.classicalWeight * value
        }
        return FightChoice(scores: scores).action
    }

    /// Returns the controller of the network in the JSON file that the
    /// environment variable `XBFIGHTNET` names, in a tuning build (the
    /// compilation condition `FIGHT_TUNING`). Returns nil when the variable is
    /// not set, and in other builds. A file that does not hold a network of
    /// the right shape stops the robot, so that a search does not go on with
    /// the classical controller.
    static func fromEnvironment() -> NeuralFightController? {
        #if FIGHT_TUNING
        guard let path = ProcessInfo.processInfo.environment["XBFIGHTNET"], !path.isEmpty else { return nil }
        guard let data = FileManager.default.contents(atPath: path), let network = FightNetwork(json: data),
              let controller = NeuralFightController(network: network) else {
            fatalError("The file \(path) does not hold a fight network with \(FightFeatures.count) inputs and \(FightChoice.optionCount) outputs")
        }
        return controller
        #else
        return nil
        #endif
    }
}
