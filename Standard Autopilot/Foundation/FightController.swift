//
//  FightController.swift
//  Standard Autopilot
//
//  The interface between the decision to fight an enemy tank and the control
//  of the tank during the fight.
//

import Foundation
import BoloKit

/// The own tank as the player sees it: the position, the turn of the tank and
/// its gun, the speed and whether the gun can fire.
struct OwnTank {
    /// The position in tiles.
    var position: Vec2f
    /// The angle of the tank and its gun in radians, as in `GSRobotGameState.tankangle`.
    var angle: Float
    /// The heading of the tank, 0 to 15.
    var heading: Int32
    /// The speed along the heading in tiles per second.
    var speed: Float
    /// The distance in tiles at which a shell of the tank explodes.
    var gunRange: Float
    /// True when the gun can fire now.
    var gunReady: Bool
    /// True when the tank sits in a boat. A tank in a boat does not fire.
    var hasBoat: Bool
    /// The armour of the tank.
    var armour: Int32
    /// The shells that the tank carries.
    var shells: Int32

    init(position: Vec2f, angle: Float, heading: Int32, speed: Float, gunRange: Float, gunReady: Bool, hasBoat: Bool,
         armour: Int32, shells: Int32) {
        self.position = position
        self.angle = angle
        self.heading = heading
        self.speed = speed
        self.gunRange = gunRange
        self.gunReady = gunReady
        self.hasBoat = hasBoat
        self.armour = armour
        self.shells = shells
    }

    /// Makes the own tank from a game state.
    init(gameState: GSRobotGameState) {
        self.init(position: gameState.tankposition, angle: gameState.tankangle, heading: gameState.tankheading,
                  speed: gameState.tankspeed, gunRange: gameState.gunrange, gunReady: gameState.gunready,
                  hasBoat: gameState.tankhasboat != 0, armour: gameState.tankarmor, shells: gameState.tankshells)
    }
}

/// What the player sees of a fight against one enemy tank on one tick.
///
/// It holds only what a player sees: the own tank, the visible enemy tanks,
/// the shells in flight and whether the terrain stops a shell. A
/// `FightController` reads nothing else. Make one for each tick.
struct FightSituation {
    var tank: OwnTank
    /// The enemy tank that the fight is about.
    var target: EnemyTank
    /// All visible enemy tanks, in the order of the game state. It includes `target`.
    var enemies: [EnemyTank]
    /// The shells in flight, of all tanks and pillboxes.
    var shells: [Shell]
    /// Returns true when a shell that flies from the first point to the second
    /// point passes only terrain that it clears. It reads the map that the player knows.
    var shellPathIsClear: (_ from: Vec2f, _ to: Vec2f) -> Bool
}

/// The keys that a fight controller presses on one tick.
struct FightAction: Equatable {
    var accelerate = false
    var decelerate = false
    var left = false
    var right = false
    var gunUp = false
    var gunDown = false
    var fire = false

    /// Presses the keys of this action on `cmd`. A key that this action does
    /// not press keeps its value in `cmd`.
    func apply(to cmd: GSRobotCommandState) {
        if accelerate { cmd.accelerate = true }
        if decelerate { cmd.decelerate = true }
        if left { cmd.left = true }
        if right { cmd.right = true }
        if gunUp { cmd.gunup = true }
        if gunDown { cmd.gundown = true }
        if fire { cmd.fire = true }
    }
}

/// Controls the tank during a fight: the turn, the drive, the gun range, the
/// shot and the dodge of incoming shells.
///
/// The start and the end of a fight are not part of this protocol. Call
/// `act(on:)` once on each tick of a fight and press the keys of the result.
/// An implementation may keep state between ticks, so make one controller for
/// each tank.
protocol FightController {
    /// Returns the keys to press on this tick of the fight.
    mutating func act(on situation: FightSituation) -> FightAction
}
