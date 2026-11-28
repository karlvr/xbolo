# XBolo Robot Interface

This page specifies the interface between XBolo and a robot, at interface
version 3. The header `BoloKit/GSRobotExternal.h` is the reference for each
field. This page gives the rules that apply to all the fields, and the facts
about the game that a robot needs.

## The rule

A robot gets the information that a player sees on the screen and in the
status panels, as exact numbers. A robot does not get information that a
player cannot see. For example, a robot does not get hidden mines, the
current state of tiles out of view, or the position of a pillbox that a tank
carries.

The rule keeps robots fair to people. It also keeps the interface close to
the brain interface of the original Bolo, which gave a brain the same view
that a player had.

When you add a field, apply this test: can a player see this value, or work it
out from the screen? If not, do not add it.

## A robot bundle

A robot is a `.xbolorobot` bundle. Its principal class conforms to
`GSRobotProtocol` (`GSRobot` in Objective-C):

- `init` is the designated initializer.
- `minimumRobotInterfaceVersionRequired` is the lowest interface version that
  the robot can use. XBolo does not load a robot that requires a version
  higher than `GS_ROBOT_CURRENT_INTERFACE_VERSION`.
- `stepXBoloRobot(with:)` gets a `GSRobotGameState` and returns a
  `GSRobotCommandState`.
- `debugInfo()` is optional. It returns property-list values that describe
  the robot's decisions, for tools such as the simulator.

Version 3 adds fields and does not change the fields of version 2. A robot
that requires version 2 works without changes.

## When a robot steps

**In the app**, the client loop calls the robot once for each game tick (50
times a second). The robot runs on its own thread. If the robot is slower
than the game, it gets the newest state and skips the states between. The
`tick` field shows the skipped ticks. Chat messages are not lost when the
robot skips a state. XBolo applies the commands when the robot returns them.

**In the simulator**, the robot steps on the game's thread, once for each
tick, and the simulator applies the commands on the same tick. A run with the
same seed gives the same result every time.

A robot must return quickly. In the app, a slow robot plays with old
information. In the simulator, a slow robot makes the test runs slow.

The pointers in a game state are valid only during the call that gets the
state. Copy the values that you keep.

## Map, positions and angles

- The map is 256 × 256 tiles. Tile (0, 0) is at the top left. X increases to
  the right (east) and y increases downward (south).
- `visibletiles[y * 256 + x]` is the tile at (x, y), as the player last saw
  it. A tile that the player has not seen is `kUnknownTile`.
- `visiblenow[y * 256 + x]` is 1 where the player sees the tile now.
- A position is in tiles, as a float. The centre of tile (x, y) is
  (x + 0.5, y + 0.5).
- An angle is in radians from 0 to 2π. The angle increases counterclockwise
  from east, and north is −y. So north is π/2 and the unit vector of angle a
  is (cos a, −sin a).
- A heading is a step of π/8 from 0 to 15, counterclockwise from east. So 0 is
  east, 4 is north, 8 is west and 12 is south.

## Inputs

### The player's tank

| Field | Meaning |
|---|---|
| `tankposition` | The centre of the tank. |
| `tankangle` | The exact angle of the tank and its gun. Shells fire along this angle. |
| `tankheading` | The heading that the tank moves along: the step nearest to `tankangle`. |
| `tankspeed` | The speed along `tankheading`, in tiles per second. |
| `tankturnspeed` | The turn rate, in radians per second. Positive turns left (counterclockwise). |
| `tankobstructed` | True when a solid tile or the shore stopped the tank on the last tick. |
| `tankhidden` | True when forest hides the tank from pillboxes: every tile within 9/16 of a tile of its centre, on each axis, is forest. Pillbox and base tiles do not count. Pillboxes never fire at a hidden tank. |
| `tankalive` | False while the tank explodes and waits to respawn. |
| `tankarmor`, `tankshells`, `tankmines`, `tanktrees` | The stocks, 0 to 40. Armour 0 is alive: the next hit kills the tank. |
| `tankhasboat` | 1 when the tank is in a boat. |
| `tankpillcount` | The number of pillboxes that the tank carries. |
| `kills`, `deaths` | The counts in this game. A change in `deaths` shows a respawn. The engine does not count kills yet, so `kills` is always 0. |
| `playernumber` | The number of this player, 0 to 15. |

### The gun

| Field | Meaning |
|---|---|
| `gunrange` | The distance to the point where shells land, 1 to 7 tiles. |
| `gunsightposition` | That point. |
| `gunready` | True when the tank fires on the next tick that it holds `fire`. |

### The builder

| Field | Meaning |
|---|---|
| `builderstate` | 0 when the builder is dead (a parachute comes), 1 in the tank, 2 out of the tank. |
| `builderposition` | The position of the builder, when it is not in the tank. |
| `buildertargetx`, `buildertargety` | The tile that the builder goes to, when it is out of the tank. |

### Other tanks, shells and builders

These lists contain only the objects that the player sees now.

| Field | Meaning |
|---|---|
| `tanks`, `tankscount` | The other tanks, without this player's tank. |
| `tankplayers`, `tankspeeds` | For each tank in `tanks`: its player number and its speed. |
| `shells`, `shellscount` | The shells in flight, with their position and exact angle. |
| `builders`, `builderscount` | The builders out of their tanks, also this player's builder. |
| `builderplayers` | For each builder in `builders`: its player number. |

### Pillboxes, bases and players

These lists have one element for each pillbox, base or player slot, in number
order. A player sees the owners in the status panels, so the lists give the
owner of each pillbox and base also when the player has not seen it on the
map.

| Field | Meaning |
|---|---|
| `pills`, `pillscount` | Each pillbox: its tile and armour where the map shows it, its owner, `friendly` and `carried`. |
| `bases`, `basescount` | Each base: its tile when the player has seen it, its owner and `friendly`. |
| `players`, `playerscount` | Each player slot: `connected`, and `allied` with this player. |
| `playernames` | The name in each player slot, or an empty string. |
| `nearestbase` | The nearest friendly base within 8 tiles, as the base panel shows it, or −1. |
| `nearestbaseshells`, `nearestbasemines`, `nearestbasearmour` | The stocks of `nearestbase`, 0 to 90. |
| `hiddenmines` | True when the game hides the mines that a player has not seen. |

An owner is a player number, or −1 for neutral. `friendly` and `allied` are
true for this player and for allies. An alliance has two sides: both players
must ask for it.

### Messages and time

| Field | Meaning |
|---|---|
| `chatmessages` | The chat messages since the previous state, oldest first, with sender, recipients and text. They include this player's own messages. |
| `messages` | Version 2: the chat lines as "name: text", without this player's own lines. Use `chatmessages`. |
| `tick` | The number of the game tick. It increases by 1 on each tick. |

## Outputs

| Field | Effect |
|---|---|
| `accelerate`, `decelerate` | Hold the accelerate or the brake key. |
| `left`, `right` | Hold a turn key. |
| `gunup`, `gundown` | Change the gun range. |
| `fire` | Fire when the gun is ready. |
| `mine` | Lay a mine under the tank. |
| `buildercommand`, `builderx`, `buildery` | Send the builder to a tile. `BUILDERNILL`, the default, does nothing. The game takes the command only when the builder is in the tank. |
| `playersToAllyWith` | Ask for an alliance with these players, by name. |
| `playersToLeaveAllianceWith` | Leave the alliance with these players, by name. Version 3. |
| `messagestosend` | Send these chat messages, to everyone, to allies or to nearby players. Version 3. |

Each command sets all the keys: the keys that it holds are down, and the other
keys are up. The keys stay so until the next command. So a robot must set each
key that it holds in each command.

Other players see a robot's messages as messages from the player. Send a
message only when a player would. The game cuts a text of 256 bytes or more.

The task of the builder depends on the command and on the tile, as the
player sees it:

| Command | On forest | On river | On land |
|---|---|---|---|
| `BUILDERTREE` | Gets trees. | — | — |
| `BUILDERROAD` | Gets trees. | Builds a bridge (road). | Builds a road on swamp, crater, rubble and grass. |
| `BUILDERWALL` | Gets trees. | Builds a boat. | Builds a wall on swamp, crater, road, rubble, grass and damaged walls. |
| `BUILDERPILL` | Gets trees. | — | Puts a carried pillbox down on swamp, crater, road, rubble and grass, or repairs a pillbox. |
| `BUILDERMINE` | Lays a mine. | — | Lays a mine on swamp, crater, road, rubble and grass. |

A road or a wall costs 2 trees, a boat 20 and a pillbox 4. Forest gives 4
trees. The builder does not work on a mined tile.

## Game facts for robots

The game engine (`bolo.h`, `client.c`, `server.c`) is the reference. These
facts affect most robots:

- **Turns.** The turn rate is 2.5 rad/s on road, grass and in a boat, 1.25 in
  forest, and 0.75 on crater, rubble, swamp and river. The rate is 0 when the robot does not
  turn, so a turn does not continue after the robot stops turning.
- **Speed.** The tank keeps its speed until it brakes: there is no friction.
  It accelerates and brakes at about 2.44 tiles/s². The top speed is 3.125
  tiles/s on road, on bases and in a boat, 2.34 on grass, 1.17 in forest and
  0.59 on swamp, rubble, craters and river without a boat.
- **Movement and aim.** The tank moves along `tankheading`, one of 16 steps.
  Shells fire along the exact `tankangle`. So a tank can drive along one step
  and aim between steps.
- **Shells.** Shells move at 6.25 tiles/s and land at the gun range. A tank shell starts 0.5 tiles ahead of the tank. The gun
  reloads in about 13 ticks, so it fires 4 shells a second at most.
- **Pillboxes.** A live pillbox fires at the nearest tank within 8.5 tiles
  that is not an ally, unless forest hides the tank (`tankhidden`). It does
  not fire while 12 of its shells fly at the tank. Its shell starts 0.5 tiles
  from the pillbox centre, passes through the tile of its own pillbox and lands
  8.5 tiles from the centre. It does not check walls: walls stop its
  shells, but each shell wears a wall down, so walls give cover only for a
  while. It aims ahead of the tank for the tank's speed on the last tick, so
  a change of speed across the line of fire makes a shell miss, but a change
  along the line does not. A calm pillbox fires every 100 ticks. Each hit on
  it costs 1 of its 15 armour and halves the interval, down to 6 ticks, and
  the interval grows by 1 tick for each 32 ticks after that. So a few hits
  make a pillbox dangerous for up to a minute. A pillbox does not repair
  itself. A tank drives over a dead pillbox (armour 0) to pick it up.
- **Damage.** A hit costs the tank 5 armour and its boat, and pushes the tank
  in the direction of the shell by 8 pixels plus 1 pixel for each 5 armour that
  the tank has lost, at 16 pixels to a tile: about 0.5 to 1.0 tiles, sliding
  over about 44 ticks. A mine takes 15 armour, or 10 when 15 would kill the
  tank. The new tank comes 300 ticks (6 seconds) after a death. The tank dies
  when its armour goes below 0. Deep sea drowns a tank without a boat.
- **Solid tiles.** Walls, live pillboxes (friendly ones too) and hostile bases
  with 10 armour or more stop a tank, and a tank drives onto a hostile base
  with 9 armour or less to capture it. A land shell turns a wall into rubble in 5 hits,
  and forest into grass in 1 hit. More hits turn rubble into river and grass
  into swamp. Shells pass over grass, road, rubble and other low terrain, but
  forest stops them. A shell from a boat explodes on land.
- **Bases.** A base refuels a tank on its tile only: 5 armour each 50 ticks,
  then 1 shell and then 1 mine each 8 ticks. The base keeps at least 5 armour.
  It has up to 90 armour, shells and mines. Each 1000/n ticks it gains 1
  armour, 1 shell and 1 mine, for n connected players. A shell hits a hostile
  base while the base has 5 armour or more, and a hit takes 5 armour.
- **Shore.** The shore pushes a boat back at 1.5625 tiles/s. A boat lands only
  when the tank is faster than that.
- **Starts.** Every start is at sea, in a boat.

## Known quirks

These come from version 2. Version 3 keeps them, so that old robots work:

- `tankdirection` and `Tank.direction` round down. For most angles they are
  one step lower than the nearest step. Use `tankheading` and `tankangle`.
- `Tank.friendly` is true when the other player asked for an alliance with
  this player, also when this player did not agree. Use `players[...].allied`
  with `tankplayers`.
- In Swift, the `BOOL` fields of `Tank` and `Builder` are `ObjCBool`. Use
  `.boolValue`. The structs of version 3 use C `bool`, so their fields are
  `Bool`.
- `builderdirection` is `atan2` of (tank − builder) in map coordinates, where
  y increases downward. So it increases clockwise, unlike `tankangle`. Use
  `builderposition`.
- The `shells` list holds 256 shells at most.
- In version 2, `buildercommand` was not set by default, so it was 0
  (`BUILDERTREE`). Each command then asked for a tree at tile (0, 0), which
  did nothing.
