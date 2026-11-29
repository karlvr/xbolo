# XBolo Brain Architecture

## Overview

A brain is a robot: a `.xbolorobot` bundle whose principal class conforms to
`GSRobotProtocol`. [INTERFACE.md](INTERFACE.md) specifies the interface: the
fields that a robot gets and sets, the conventions for positions and angles,
and the facts about the game that a robot needs.

The Standard Autopilot bundle holds the brains of this project. Its principal
class is `BaseCollectorBrain`. `StandardAutopilot.swift` is the original
sample robot, and the bundle does not use it.

## Layers

The brain has two layers:

- **Foundation** holds parts that any brain can use. They do not decide what
  to do. They find out about the world and carry out a decision.
- **Brains** hold the decisions. A brain is a state machine on top of the
  foundation parts.

### Foundation

| File | Purpose |
|---|---|
| `GameConstants.swift` | Values from the engine, such as speeds, acceleration and stopping distance, and the conversions of angles and headings. |
| `WorldModel.swift` | The map as the player sees it: terrain classes, bases and pillboxes from the lists of the game state, the danger from hostile pillboxes, lines of fire, firing spots, the nearest safe tiles and bases, the deep forest tile where a tank hides, and places for the builder, with the work that each place needs (`PillSpot`). |
| `FiringSpots.swift` | Finds a tile from which the tank shoots a pillbox through forest or walls that the shells clear, counts the shells of that cover, and gives the reason why each tile of the shooting ring of a pillbox is not a plain firing spot. |
| `FireLines.swift` | The lines along which friendly pillboxes fire at the enemy tank that they target, and the queries that test a position or a walk against them. |
| `PillHeat.swift` | Estimates how often each pillbox fires, from the armour changes that the player sees. |
| `Navigation.swift` | A* path search over the map, with costs for terrain and danger, on foot and in a boat. It can plan through walls that the tank shoots on the way, and back to a boat and across the sea. It can add a cost for the tiles within 9 tiles of enemy tanks, for a retreat. |
| `Steering.swift` | Turns a target or a path into accelerate, brake and turn keys. It follows a path by pure pursuit and brakes for corners and arrivals. |
| `ShellDodger.swift` | Changes the speed of the tank so that approaching shells miss. It reads the tank and the shells as plain values, and its hit distance and look-ahead are settings. |
| `WallTake.swift` | Plans a wall or a pillbox that stops a pillbox's shells while the tank shoots it, and finds the directions in which the tank's shells pass it. |
| `Aiming.swift` | Chooses the gun range and the fire key for a target. |
| `ProgressTracker.swift` | Finds a stuck tank from its position, the tick and `tankobstructed`. |
| `TileTraffic.swift` | Counts how often the tank drives onto each tile on foot, to find the places for roads. |
| `ThreatWatch.swift` | Keeps the steps of the last enemy tank within 30 tiles and the last loss of a friendly base. |
| `ExplorationMemory.swift` | Keeps the tick at which the tank last had each place of a grid of 8 tiles in view, and the chunks of the map that the tank could not reach, with a memory of 3 minutes. |
| `RespawnModel.swift` | Learns from the stocks at each spawn whether a death refuels the tank (a new tank has 20 shells or more), keeps the starts where the tank spawned, and gives the cost of a death: 300 ticks and the drive from the likely start. The likely start follows the weights of the game: no weight within 8.5 tiles of a pillbox of another player, and more weight near a neutral or friendly base. |
| `EnemyWatch.swift` | Estimates the armour of each enemy tank from the hits of the tank's shells: a new tank has 40 armour, each hit takes 5, and a tank that was out of sight for 6 seconds counts as new. |
| `ChaseWatch.swift` | Measures how often each enemy tank hits the tank while it chases. It finds the source of each hit on the tank from the shell that ends its flight at the tank and the fall of the armour by 5: an enemy tank in gun range on the line of the shell, a hostile pillbox in its range, or no visible source. For each enemy tank it keeps the hits for each second of chase, from a prior rate with a small weight. A chase is the time in which an enemy tank hunts the tank and the tank does not fight back. |
| `FightController.swift` | The interface between the decision to fight and the control of the tank in the fight: the visible state of one tick (`FightSituation`, with `OwnTank`), the keys to press (`FightAction`) and the protocol `FightController`. |
| `ClassicalFightController.swift` | The fight controller of rules: it aims where a shell meets the enemy tank, keeps the distance, sets the gun range, fires and dodges shells. It also gives the rules for aim and fire to states outside a fight. |
| `FightParameters.swift` | The constants of the classical fight controller as one value, with a name for each constant. A robot built with the compilation condition `FIGHT_TUNING` can read changes to them from a JSON file. The normal build does not read the file. |
| `NeuralFightController.swift` | A fight controller that a small network drives (`FightNetwork`: one hidden layer of `tanh` units). The network reads what the player sees of the fight and the keys that the classical controller chooses (`FightFeatures`), and adds a score to each option of the turn, the drive, the gun range and the shot (`FightChoice`). The choice of the classical controller adds 1 to the score of its options, so a network whose outputs are all 0 fights like the classical controller. Only a tuning build loads a network, from the JSON file that `XBFIGHTNET` names. |
| `FightOrFlight.swift` | Weighs a retreat against a fight for a tank with an enemy tank near: the armour at which the tank retreats now, and the advice to carry on, retreat or fight. |
| `HostileBaseArmour.swift` | Estimates the armour of each hostile base from its owner changes, the refill, the shells that the tank fires at it and the shells that fly on past it (a base with less than 5 armour does not stop a shell). |
| `BaseStocks.swift` | Remembers the armour, shells and mines of each friendly base with the tick of the sighting, and estimates the stocks now from the refill. |
| `RefuelPlanner.swift` | Gives the cost of a refuel base from the drive, what the base can give and what the tank still lacks. |
| `Posture.swift` | Chooses the strategy (quick expansion or attrition) and the care (careful or fast) from the threats and from the pillboxes that the tank carries. |

### Base Collector brain

`BaseCollectorBrain` captures bases. `BaseCollectorBrain.swift` holds its
state machine, its goals and refuelling, and these files add the rest:

| File | Purpose |
|---|---|
| `BaseCollectorBrain+Exploration.swift` | Explores where the most unknown map is near. After a round on foot and a round with a boat that find nothing more, it stops. In a game with opponents, it then visits a place that the tank has not seen for 5 minutes, as its lowest priority. |
| `BaseCollectorBrain+Respawn.swift` | Decides when a death costs less than a trip to a base (`refuelsByDeath`), and puts carried pillboxes down on the map when it has no friendly base. |
| `BaseCollectorBrain+Pillboxes.swift` | Attacks pillboxes in sorties and picks them up. It chooses the pillbox that covers a friendly base first, and picks the cheapest pillbox for which the tank has a way to a firing spot. |
| `BaseCollectorBrain+Fights.swift` | Decides when a fight starts and ends, and gives the tank to the fight controller (`FightController`) while it lasts. It also fires back from a base. |
| `BaseCollectorBrain+Builder.swift` | Puts pillboxes down, repairs them, gets trees and builds roads. While the builder is out, the tank waits for it when it is more than 4 tiles away, cannot walk to the tank, or before the tank goes on water, and fetches a builder that cannot walk back. It leaves the builder only in a fight, an escape, a sortie under fire, a retreat from an enemy tank, or in the range of a hostile pillbox. |
| `BaseCollectorBrain+Trees.swift` | Goes to forest for the trees that a goal needs, and works out the tree budget. |
| `BaseCollectorBrain+Forts.swift` | Chooses the fort, takes pillboxes to it, and makes friendly pillboxes fire fast when an enemy tank comes near. |
| `BaseCollectorBrain+Walls.swift` | Shoots walls on the path to rubble. |
| `BaseCollectorBrain+Boats.swift` | Builds a boat on a river, to reach other islands. |
| `BaseCollectorBrain+Refuel.swift` | Ranks the safe friendly bases for refuelling, with a cost for enemy tanks that stand near the drive or the base, and decides when the tank leaves a base that has nothing more to give. |
| `BaseCollectorBrain+Hiding.swift` | Hides a retreating tank in deep forest while an enemy tank hunts it and the base is far. |

Its states are:

| State | Behaviour |
|---|---|
| `scanning` | Choose a target base. The cost of a base is its distance plus a cost for each hostile pillbox that covers it. |
| `navigatingToBase` | Follow the path to the target base. |
| `attackingBase` | Shoot a hostile base until its estimated armour is below 10, then drive onto it. When the base stops the tank, shoot again. |
| `retreatingToRefuel` | Go to the safe friendly base with the lowest refuel cost when the armour is low, or when the shells run out during an attack on a base. The cost counts the drive, the time that the base needs, what it cannot give, and the enemy tanks near the drive or the base. The path keeps away from enemy tanks. The brain changes the base on the way when the stocks that it sees are different. When an enemy tank hunts the tank and the base is more than 12 tiles away, the tank hides in deep forest within 7 tiles (`BaseCollectorBrain+Hiding.swift`), for at most 10 seconds. |
| `refueling` | Stay on a friendly base until the stocks are full, and, for 3 seconds after a hit, fire at an enemy tank in range without a move off the base. When the base has nothing more to give, go on if the tank has armour 15 above the retreat armour and 10 shells, else go to a better base, else stay. |
| `exploring` | Go to the place that shows the most unknown tiles for its distance, when the brain has no target. When the reachable map has been seen, go to the place that the tank saw longest ago (at least 5 minutes), and choose the goal again each second. |
| `escaping` | Leave the range of hostile pillboxes, or the fire line of a friendly pillbox. |
| `attackingPill` | Shoot a pillbox to armour 0 in short sorties, and then drive over it to pick it up. |
| `fightingTank` | Shoot an enemy tank within 6.5 tiles. The brain ends the fight, and the fight controller controls the tank: it aims where the shell meets the tank, keeps a distance, fires and dodges shells. `FightParameters` holds the distances of the classical controller. |
| `buildingBoat` | Drive next to a river that reaches the sea, and build a boat on it. |
| `angeringPill` | Shoot a friendly pillbox about 3 times when an enemy tank is in its range, so that it fires fast at the enemy. |
| `fetchingBuilder` | Drive to the builder when it cannot walk to the tank for 2 seconds (a river, a wall or a corner stops it, or the tank is on water), or when it has been out for 30 seconds while the tank has no goal. The fetch may take twice the usual time of its path. After a failed fetch, the tank does not wait for the builder for a minute. |
| `gettingTrees` | Drive to the nearest safe forest tile, stop next to it, and send the builder for trees until the tank has the trees that a goal needs. The state ends after 40 seconds. |

A fight starts in any state when an enemy tank with a clear shot comes near
and the tank has 20 armour, except during a retreat, an escape or the fire
of a pillbox. In any state the tank fires at an enemy tank in its line of
fire.

An enemy tank within 11 tiles that does not move away is a hunter
(`FightOrFlight`). The brain keeps the hits that it landed on each enemy tank
(`EnemyWatch`), and compares the hits that each tank can still take.

- **Retreat armour.** With no hunter, the tank retreats at the armour of
  its risk profile. The profile is tuned for the hits that a robot lands in a
  chase (0.25 a second, `ChaseWatch`). A hunter within 8 tiles that moves
  towards the tank at 0.3 tiles a second or more, and that is stronger than the
  tank, raises the retreat armour when its measured rate is higher: by 5 armour
  for each hit that the way to the base costs at the excess rate, at most to 20
  armour. A hunter that hits at the rate of a robot or less leaves the armour
  of the profile. A tank that is as strong as the hunter keeps the armour of
  its profile.
- **Fight or flight.** The tank is as strong as the hunter when it can take as
  many hits as the hunter, and has 2 shells for each hit that the hunter can
  take. A tank that is as strong turns and fights when it has a clear shot
  within 6.5 tiles, with any armour, also during a retreat. A tank at the
  retreat armour with such a shot also fights when the way to the base costs as
  many hits as it has left and it has 8 shells: a retreat would give the hunter
  free hits. A tank on a base with less than 20 armour does not leave the base:
  for 3 seconds after a hit it turns to the enemy tank and fires from the
  base. It does not fire without a hit, because a base refills shells slowly,
  and a tank without shells waits long on its base.
- **Away from the hunter.** The choice of the refuel base adds the cost of
  enemy tanks that stand within 7 tiles of the drive or within 9 tiles of the
  base, and the path of a retreat adds a cost to each tile within 9 tiles of an
  enemy tank. Each cost is scaled by the caution that the enemy earns, from 0 to
  1 (`avoidanceWeight`). The caution is 0 when the sum of the measured rates of
  all opponents is the rate of one robot (0.25 hits a second) or less, and 1
  when it is twice that rate or more. So a duel against a robot has the plain
  retreat of the profile, a duel against a person who hits often has the full
  cost, and a game with 3 opponents has the full cost.
- **Hiding.** A tank in deep forest is hidden from other tanks that are more
  than 3 tiles away. The tank hides during a retreat when a hunter is near and
  the base is far, and goes on when no enemy tank was within 14 tiles for 3
  seconds, when one comes within 3.5 tiles, or after 10 seconds.

The brain attacks a hostile base only when no live hostile pillbox covers it,
because a hit on a base heats its owner's pillboxes near it.

The brain chooses a posture in each step, on two axes (`Posture`). The
strategy is quick expansion or attrition. The care is careful or fast.

- With no opponent in the game, the posture is quick expansion and careful.
  An opponent is a connected player who is not an ally.
- With opponents, the care is fast, except while the tank carries pillboxes
  that it must put down (in quick expansion, the one blocker does not count).
  A tank that carries such pillboxes is careful, and it does not attack
  hostile bases: a pillbox that the tank drops when it dies has 0 armour and
  goes to the enemy.
- With opponents, the strategy is quick expansion when no enemy tank was
  within 30 tiles for 1 minute and no friendly base was lost for 2 minutes.
  Otherwise it is attrition. The start of a game with opponents counts as a
  threat, so the brain plays attrition until it has been quiet.

Quick expansion takes pillboxes fast. The tank keeps one carried pillbox to
block shells, and it puts 1 pillbox at each friendly base. It builds no fort.
Attrition builds forts (4 pillboxes at each base of the fort group, delivery
of carried pillboxes to the fort, angry pillboxes) and puts 2 pillboxes at
the other bases.

The care sets the risk profile. A respawn gives full stocks after 6 seconds,
so in a race for bases a long trip to a base or a long detour costs more than
the risk of a death. With fast care, the brain retreats at 10 armour, which
still takes two hits, and a damaged tank fears pillboxes at most twice as much
as an undamaged one. With careful care, it retreats at 15 armour, and a
damaged tank fears pillboxes up to 8 times as much. Alone, the fast profile
doubles the deaths, so the careful profile stays.

When the tank stops moving while it drives, the brain gives up its goal and
closes the tile that stopped it to paths: a hostile base for a minute, or
the tile of an enemy tank for 10 seconds. Then the path goes around it, and
a retreat that finds no path to its base goes to another base.

The order of goals is:

1. With carried pillboxes to put down and fewer than 4 trees for each,
   get trees. This comes before every other goal.
2. Pick up a dead pillbox within 15 tiles. A tank that dies drops its
   pillboxes with 0 armour, and any tank can pick them up.
3. With opponents, take carried pillboxes to the fort.
4. Capture neutral bases.
5. With opponents, attack a pillbox near the fort, for the fort.
6. Capture hostile bases that no live hostile pillbox covers, unless the
   tank carries pillboxes to put down.
7. Pick up dead pillboxes, and build a boat for a base on another island.
   A boat needs 20 trees, so the tank gets them first.
8. Attack a pillbox of an enemy player that guards a hostile base, so that
   the base opens. This goal waits while a neutral pillbox is ready to
   attack, because that pillbox is an easier target.
9. With 5 shells or fewer, refuel before anything else: every target but a
   neutral base needs shells.
10. Explore while there are bases or pillboxes that the player has not
    seen, until a round on foot and a round with a boat find nothing more
    to reach. The brain remembers the places that it could not reach for 3
    minutes. It looks again when the tank gets a boat.
11. Take a live pillbox, neutral or hostile, that covers a friendly base
    (`guardPillTarget`). The tank needs 35 armour and 20 shells, and no enemy
    tank may have come within 30 tiles for 2 minutes. When no way leads to
    a firing spot for that pillbox, the pillbox that covers its firing
    tiles comes first. The tank needs no safe base for this: the covered
    base is not safe until the pillbox falls.
12. Attack the other live pillboxes. A pillbox attack that needs walls or a
    blocker pillbox gets the trees first.
13. In a game with opponents, visit a place that the tank has not seen for
    5 minutes, when the map has been explored and the tank has the armour
    for it.
14. Park.

A retreat and an escape come before all of these.

When the brain parks, it first gets trees if it has fewer than its tree
budget (only in a game without opponents). Then it refuels on a safe base, or it leaves the range of
hostile pillboxes, or it brakes. Without a safe base, and without shells or
without the armour and shells for an attack on the pillbox that covers a
friendly base, it refuels on a friendly base that only one calm pillbox
covers: the pillbox takes 5 armour each 100 ticks, and the base gives 5
armour each 50 ticks. The tank leaves such a base as soon as it can fight,
to take the pillbox, and does not wait for a full stock under its fire.

### Pillbox attacks

A pillbox halves its fire interval with each hit, so a lone tank cannot kill
a full pillbox in one fight. And a turn away under fire costs more armour
than the fight. So the brain attacks in sorties:

1. It picks the cheapest pillbox for which it has a way to a firing spot
   (see below), and waits until the pillbox is cool enough: an estimated
   fire interval of 30 ticks with 2 or more bases to refuel on, else 60.
2. It drives to a firing spot: a land tile 6.3 to 7 tiles from the pillbox,
   at the edge of the reach of the tank's gun, on the side that faces the
   tank, with a clear line of fire, out of the range of other pillboxes, and
   with room behind it. The tile must be known: a tile that the tank has
   not seen does not count.
3. It fires until its armour only just covers the hits that push it out of
   the pillbox's reach, and one more hit for the way home. A hit pushes the
   tank 0.5 to 1 tile from the pillbox, and the spot is at the edge of the
   reach of the gun, so one hit can put the tank out of reach. While the
   tank has more armour than it needs for the drive back in and for the way
   out, it drives back in and fires on. Then it stands still, and the hits
   push it out. The armour that it needs is 5 armour for each hit that the
   pillbox lands during the drive (about 1 second: a hit each fire interval of
   the pillbox, from the pillbox heat), 5 for each hit on the way out (at
   most the hits that push the tank out of reach), 5 for one more hit, and 5
   for the way home. A pillbox that fires each 50 ticks or slower needs 20 to
   25 armour, one that fires each 25 ticks needs 35, and one that fires each
   12 ticks or faster needs 45 or more, so the tank does not drive back in
   under a hot pillbox.
4. It refuels and attacks again.

The tank ends most sorties with the message "Out of range of pillbox N".
The message marks the end of a sortie, not a fault. But in 69 sorties of
the earlier brain (24 games of 30 minutes with 3 robots), 40 ended because a
hit pushed the tank out of the reach of its gun, with 26.6 armour left on
average, and 10 ended with 39.5 armour left because the tank lost the clear
line of fire for a moment while it braked. The tank now drives back in and
fires on while it has more armour than it needs for the drive and the way
out (see above), and it drives back to the firing spot for up to half a second
when it loses the line. Sorties now end at 20.4 armour on average, with 6.5 armour left on the
pillbox (before: 7.7).

The ways to a firing spot, in the order of their cost:

1. **A plain spot** (`WorldModel.firingSpot`): a clear line of fire, and no
   other live pillbox fires at the tile.
2. **A spot behind cover** (`WorldModel.coveredFiringSpot`): forest or walls
   stand on the line of fire, at most 6 shells of the tank in all (1 for a
   forest tile, 5 for a wall). The pillbox fires at a tank on the tile too,
   and its shells clear the same cover, so the cover falls from both
   sides. The tank fires at the cover until the line is clear, and drives
   back in when a hit pushes it out of reach. The brain uses this way only
   when no enemy tank came within sight for 2 minutes.
3. **Walls** that the builder builds against the other pillboxes that fire
   at the spot, and against the pillbox itself (the wall take, below). The
   brain gets the trees for the walls first. It plans this way only when no
   enemy tank came within sight for 2 minutes.

A pillbox with none of these ways is not a target. The brain does not pick
it and then give it up: it picks the cheapest other pillbox. A way costs
more than a plain spot, in tiles: 4 and 2 for each shell for cover, 30 for
walls. Another pillbox that fires at the firing tiles of the target counts
40 tiles, so the brain takes the covering pillbox first, when it has a
firing spot of its own. For a pillbox that covers a friendly base, the
brain does the same explicitly (`guardPillTarget`).

When one sortie cannot kill the pillbox, the brain first puts a block on
the pillbox's line of fire, next to the pillbox, on the side that faces the
tank. A pillbox aims at the centre of the tank, so the block stops its
shells. The tank aims at a part of the pillbox tile where its own shells
pass the block (`WallTake.swift`). The block is a carried pillbox when the
tank has one, because it stops 15 shells, or else a wall, which stops 5.
The tank waits out of range while the builder builds it. After 4 hits a
pillbox fires about twice as fast as a tank, so one block does not give a
one-pass take of a full pillbox, but it adds about 4 hits to the sortie.
The brain plans a block only for a firing spot on its own side of the
pillbox.

### Death as a refuel

A dead tank comes back after 300 ticks (6 seconds) at one of the starts of
the map, with 40 armour. In an open game it also has 40 shells, 40 mines and
40 trees. In a tournament game it has 2 shells for each neutral base and no
mines or trees, and in a strict game it has none of them (`client.c`,
`spawn`). The tank drops the pillboxes that it carries, with 0 armour, and any
tank can pick them up. The game does not use a start within 8.5 tiles of a
pillbox of another player, and it likes a start near a neutral or friendly
base.

A player does not read the game type. The brain learns from the shells of the
tank at each spawn, the first spawn of the game too: with 20 shells or more, a
death refuels the tank (`RespawnModel`). The brain then compares, for a
tank that carries no pillbox, a trip to the nearest safe friendly base with a
death. The trip costs the drive there, the refuel and the drive back. The
death costs 300 ticks and the drive from the likely start back to the place
of the tank. When the death costs 150 ticks less, or when the tank has no safe
base, `refuelsByDeath` is true. Then:

- The tank does not retreat at its retreat armour.
- A pillbox attack needs no safe friendly base, and the tank always counts as
  ready for it (35 armour and 20 shells are not needed).
- A sortie does not end because the armour is low, and the tank drives back in
  when a hit pushes it out of reach. A tank without shells stays in the fire
  of the pillbox until the pillbox kills it, and takes another pillbox after 5
  seconds without a hit.

A tank that carries a pillbox keeps the careful rules, because it would drop
the pillbox. On a map with no friendly base, the builder puts a carried
pillbox down 1 to 2 tiles from the tank, when no hostile pillbox is in range
and the pillbox does not close the way out. At most 2 pillboxes stand within 4
tiles of the tank.

### Boats

The game keeps a boat on a river tile when the tank lands from it, and loses
it when the tank lands from the sea. The pathfinder searches each tile on
foot and in a boat: on foot the tank boards a boat tile, and in a boat it
leaves the boat on land. A landing from the sea costs more, so paths land
through a near river. Exploration goes on foot until a round on foot finds
nothing more; then it may take a boat to other islands. When the tank has no
boat and cannot walk to one, and there is more to reach, the builder builds
a boat on a river that reaches the sea, for 20 trees.

### Danger

The danger of a tile comes from the live hostile pillboxes that can fire at
it: more for a hot pillbox, much more for a damaged tank (less in a game
with opponents), and most for a boat, which one hit sinks. Tiles near the
last 8 places where the tank died count as dangerous too, so that a respawn
does not take a fatal path again.

### Builder

The brain counts how often the tank drives onto each tile on foot. While the
tank waits on a safe friendly base, the builder does the first of these
jobs that it can:

1. It puts a carried pillbox down 2 to 3 tiles from the base
   (`PillSpot`). A pillbox goes on any land tile but a base, and the game
   needs at most one step first, so the brain ranks the tiles by that step:
   a tile that takes a pillbox as it is (swamp, crater, rubble, grass), a
   road, forest (the builder cuts it first, and gets 4 trees), river (the
   builder builds a bridge first, for 2 trees on top of the 4 of the
   pillbox), and a wall (the tank shoots it to rubble from the base: the
   game does not let the builder put a pillbox on a damaged wall). A
   pillbox stops tanks, so a tile does not count when the pillbox on it
   would close the way between the base and the rest of the map, and tiles
   that the tank drives over often count less. A base with no tile 2 to 3
   tiles away takes a tile next to it.
2. It repairs a damaged friendly pillbox near the base.
3. It gets trees from forest within 8 tiles when the tank has fewer than its
   tree budget, from the forest that the tank crosses most first.
4. It builds a road on the tile within 8 tiles where a road saves the most
   time over the crossings so far. A road on river, swamp, crater or rubble
   saves 1.4 seconds for each crossing, and a bridge also keeps the river
   from taking shells and mines. The builder keeps 6 trees for a pillbox.

The builder works on a tile only when the tile is safe (`builderIsSafe`): no
hostile pillbox covers it, no enemy tank is within 10 tiles of it, and the
walk from the tank to it does not come within a tile of a fire line (see
Fire lines). The same check applies on a base and away from it.

The tree budget (`treeBudget`) is what the brain needs now: 4 trees for each
carried pillbox, 2 for each wall that the next pillbox take needs, 20 when a
goal needs a boat, and 20 for roads and repairs, at most 40. A full stock of
40 is a waste, because trees grow back slowly. In a tournament game the tank
spawns without trees, so most trees come from the builder. While the tank
drives on foot with fewer trees than the budget, the builder gets trees from
forest within 3 tiles. The builder does not work in the range of hostile
pillboxes or within 10 tiles of an enemy tank.

When an enemy tank is 7.5 to 12 tiles from the tank, and the tank is nearly
still and has a builder, a carried pillbox and 4 trees, the builder puts one
pillbox down at once (`nearEnemyPillSpot`). The builder stays in the tank when
the enemy tank is nearer, because the enemy shoots the builder: in tests, half
of the builders that went out for a pillbox with an enemy tank within 7 tiles
died. The tile is 1 to 2 tiles from the tank, the enemy tank
is in the range of a pillbox there with no wall in between, the tank is
not on the fire line of the new pillbox, and the pillbox does not close the
way out from the tile of the tank. A pillbox on the map has 15 armour
and stays ours when the tank dies. A pillbox that the tank carries when it
dies has 0 armour and goes to the enemy. The brain puts at most 4 pillboxes
down in this way within 4 tiles of the tank.

In a game without opponents, the path search also prefers the tiles within 2
tiles of forest while the tank has fewer trees than the budget and drives to
explore, to attack a pillbox or to a hostile base. A race for a base, a
retreat, an escape and a fight keep the plain paths. With opponents, duels
showed that the detours cost more than the trees give.

### Trees for a goal

A goal that needs trees that the tank does not have starts a trip for trees
(`gettingTrees`): a wall or a blocker pillbox for a pillbox take (2 trees,
or 4 with a carried pillbox), the carried pillboxes (4 for each) and a boat
(20). Carried pillboxes come first: the trip starts as soon as the tank has
picked them up. The
tank drives to the nearest forest tile within 20 tiles that no hostile
pillbox covers, with no enemy tank within 10 tiles and a path of low cost. It
stops within 1.8 tiles of the tile and sends the builder for trees. The trip
ends when the tank has the trees that the goal needs and its tree budget, after
40 seconds, or when a hostile pillbox covers the tank. A trip that ends
without the trees that the goal needs blocks new trips for 30 seconds, and
the goal then goes on as before, for example with an abandoned attack. After
a trip for a take, the brain goes back to the attack. After the other trips
it chooses its goal again.

### Forts

In attrition, the brain builds a fort: the friendly base with
the most friendly bases within 10 tiles, and those bases. The builder puts
up to 4 pillboxes around each base of the fort, and 2 around other bases.
Each pillbox is 2 to 3 tiles from its base, so the pillboxes of one base
cover each other. The tank takes its carried pillboxes to the fort when that
is at most 25 tiles farther than the nearest safe base, and stays on the
base until the builder has put them down. While it waits, it shoots the wall
that the next pillbox needs, in the state `refueling`. A base can still
have no tile, for example when only sea and walls that the tank cannot hit
surround it, or when each tile would close the way to the base. Then the
tank takes the pillboxes to the nearest other safe base that has a free
tile. On Everard Island each base has a tile. It attacks
pillboxes within 12 tiles of the fort that no other pillbox covers, to get
more.

A pillbox fires only at the nearest hostile tank, and each hit on it halves
its fire interval, also a hit by its owner. So when an enemy tank is in the
range of a friendly pillbox that fires slowly, the brain shoots that pillbox
until it fires each 12 ticks, and the builder repairs it later. It does so
only while the tank is clear of the fire lines of friendly pillboxes.

In quick expansion, the brain does not build forts: they cost time and
defend against nobody who is near.

### Fire lines

A friendly pillbox fires at the nearest enemy tank in its range of 8.5 tiles.
Its shell starts 0.5 tiles from the pillbox, and it hits each tank that it
meets, also a tank of its owner. It also kills a builder that it passes. So
the segment from the pillbox to that enemy tank is dangerous for our tank and
our builder. The world model keeps these segments (`fireLines`), cut short at
the first wall, forest, boat or pillbox on the way, and it treats a distance
of 1 tile from a segment as dangerous.

- The brain does not make a pillbox angry while the tank is on or within 1.5
  tiles of a fire line, and it stops when the tank comes onto one.
- A tank that stands and waits on a fire line (on a base, at forest, at a
  river) moves off it, in the state `escaping`. A tank that needs armour
  stays on its base. A retreat and the choice of a base to park on prefer a
  base off the fire lines, when one is within 25 tiles more.
- The builder does not go to a tile when its walk from the tank comes near a
  fire line.

### Walls

Paths to bases, exploration and pillbox attacks can go through walls: the
tank stops 3 tiles from the next wall on its path and shoots it to rubble.

## Simulator

The simulator (`Simulator/`) runs the game engine and one robot without the
app. It runs faster than real time and gives the same result for the same
seed. It writes a trace, events, a summary and a picture of each run. The
scenarios in `Simulator/Scenarios` and `Simulator/Islands` test a robot, and
`run-scenarios.py` compares the results with an earlier run.
[Simulator/README.md](../Simulator/README.md) describes how to use it.

Use the simulator for each change to a brain. A change that makes one
scenario better can make another worse, and only a full run shows that.
