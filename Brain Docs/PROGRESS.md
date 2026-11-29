# Robot progress report

This report covers the work on the robot brain on the branch
`claude/brain-on-develop`, from the simulator to duels between robots and
robot players in games against people.

## Summary

- **Simulator.** `xbolo-sim` plays a robot on a map, alone or against
  opponent robots, more than 100 times faster than real time, and gives the
  same game for the same seed. It plays open, tournament and strict games.
  20 scenarios, 48 random islands, a scenario runner and a duel runner test
  each change. See [Simulator/README.md](../Simulator/README.md).
- **Interface version 3.** A robot gets what a player sees, as exact numbers:
  the exact angle, speed and heading of the tank, the gun, the builder, the
  lists of pillboxes, bases and players, chat, and the tick. It can send chat
  messages and leave alliances. Version 2 robots work without changes. See
  [INTERFACE.md](INTERFACE.md).
- **Brain.** The robot captures every base on Everard Island and on 48
  random islands, attacks and captures pillboxes, puts them down to defend
  its bases, shoots through walls on its way, fights enemy tanks, takes a
  boat to other islands, and builds a boat when it needs one. The builder
  gets trees on the way and builds roads and bridges on the slow tiles that
  the tank crosses most. In open duels the robot holds clearly more bases
  than the three earlier robots that the duels test.
- **Forts and sieges.** With opponents, the robot builds a fort around its
  best group of bases, makes its pillboxes fire fast at an enemy tank, and
  attacks the pillboxes that guard an enemy's bases. It refuels before it
  explores when it is out of shells, picks up dead pillboxes near it first,
  and fetches a builder that cannot walk back.
- **Robot players.** `xbolo-brain` joins a game over the network as a robot
  player and records the game. The Robots menu of the app adds robot
  players to the current game. See
  [Brain Client/README.md](../Brain%20Client/README.md).

| Test | Original brain | Now |
|---|---|---|
| Small scenarios | 0 of 12 pass | 40 of 40 runs pass, in 20 scenarios |
| Everard Island, 10 minutes, 8 seeds | 2 bases in 3 seeds, 5 deaths | 88 of 88 bases, 6 deaths |
| Everard Island, 30 minutes, 24 seeds, open | — | 264 of 264 bases, 183 pillboxes, 87 deaths |
| Everard Island, 30 minutes, 24 seeds, tournament | — | 264 of 264 bases, 187 pillboxes, 72 deaths |
| 12 islands, 5 minutes | 44 bases, 97 deaths | 78 of 78 bases, all 12 pass |
| 24 islands used in tuning, 5 minutes | — | 149 of 149 bases, 48 of 75 pillboxes, 6 deaths |
| 24 other islands, 5 minutes, not tuned | — | 141 of 141 bases, 46 of 91 pillboxes, 13 deaths |

The robot captures all 11 bases of Everard Island in a median of 4.3
minutes.

## Benchmark

`Simulator/benchmark.py` runs the same tests after each main change. Each
line is the median of 24 games of 60 minutes alone on Everard Island.

| Commit | Game type | All bases | All bases and pillboxes | Pillboxes at 30 / 60 minutes | Deaths |
|---|---|---|---|---|---|
| e9e2ee7 | Tournament | 24 of 24, 5.2 min (worst 9.2) | 0 of 24 | 7 / 11 of 16 | 86 |
| e9e2ee7 | Open | 24 of 24, 4.9 min (worst 6.4) | 0 of 24 | 8 / 10.5 of 16 | 80 |

The robot never holds every pillbox of Everard Island in an hour alone, so
the pillboxes at 60 minutes show the progress until it does.

## Duels

`Simulator/duel.py` plays duels of 10 minutes on Everard Island, 128 seeds
in each direction, 256 games in all. It takes about 4 minutes.

The bases at the end of one duel vary much: a small event early in a game
changes the rest of it. So the table gives the mean difference between the
two robots of the bases that each held over the whole game, with its
standard error. A difference of less than about 0.4 bases per game is not
clear.

| Robot | Opponent | Deaths | Opponent deaths | Bases at the end | Bases held, difference per game |
|---|---|---|---|---|---|
| Before the risk changes | With boats and repairs | 557 | 405 | 1434 against 1342 | +0.16 ± 0.19 |
| Retreat at 10 armour | With boats and repairs | 619 | 460 | 1453 against 1340 | +0.39 ± 0.18 |
| Now | With boats and repairs | 683 | 458 | 1526 against 1267 | +0.64 ± 0.18 |
| Now | With fights | 625 | 467 | 1529 against 1242 | +0.71 ± 0.17 |
| Now | Before fights | 278 | 740 | 1552 against 1244 | +0.86 ± 0.17 |

On 128 other seeds, the robot now holds +0.83 ± 0.18 bases per game more
than the robot with boats and repairs, against +0.16 ± 0.18 before the
risk changes. These duels were open games.

### Tournament duels

Most people play tournament games, so the duels are tournament games now.
In a tournament game a tank spawns with 2 shells for each neutral base, and
without mines or trees. A death costs more: after the neutral bases are
gone, the tank spawns without shells and must refuel before it can attack.

| Robot | Opponent | Deaths | Opponent deaths | Bases at the end | Bases held, difference per game |
|---|---|---|---|---|---|
| Before roads | With boats and repairs | 506 | 408 | 1453 against 1354 | +0.24 ± 0.17 |
| Before roads, careful profile with opponents | Before roads | 408 | 415 | 1364 against 1442 | −0.28 ± 0.17 |
| Now, with roads | Before roads | 453 | 420 | 1427 against 1381 | +0.08 ± 0.15 |

The lead over the robot with boats and repairs is smaller than in open
games. The fast risk profile still holds more bases than the careful one,
with almost the same deaths, so it stays. Roads make no clear difference in
duels.

### Robots with other goals

Duels between versions of one brain share its blind spots: neither robot
takes pillboxes early, so a fort or a siege has nothing to work against.
So the robot is now also tested against a pool of variants of itself, each
with its own switches, and in four-player games (`Simulator/ffa.py`). The
racer is the robot before forts and sieges, and the fortifier is the robot
with them. All results are tournament games, 256 duels of 10 minutes unless
the table says otherwise.

| Robot | Opponent | Bases held, difference per game |
|---|---|---|
| Fixes, with a siege on any pillbox | Racer | −0.33 ± 0.14 |
| Fixes, with a siege on any pillbox | Fortifier | +0.10 ± 0.15 |
| Fortifier, with a siege on any pillbox | Racer | −0.39 ± 0.14 |
| Fixes without a siege | Racer | +0.07 ± 0.15 |
| Fixes, with a siege on enemy pillboxes only | Racer | +0.03 ± 0.15 |
| Fortifier, with a siege on enemy pillboxes only | Racer | +0.01 ± 0.15 |
| Now | Racer | +0.01 ± 0.14 |
| Now, 30 minutes | Racer | +0.32 ± 0.21 |
| Now, first of four players, 128 games | Three racers | +0.01 ± 0.12 |

The fixes are: refuel before exploring when out of shells, refuel under a
calm pillbox, fetch the builder, and the siege. A siege on neutral pillboxes
cost about 0.4 bases per game in duels: in robot duels the pillboxes that
guard an enemy's bases are mostly neutral, and an attack on them costs time
that the race for bases needs. A person's bases are guarded by the person's
own pillboxes, so the siege takes only those.

Alone, the fort cost pillboxes: 12 of 24 games of 30 minutes passed, with
120 pillboxes against 187. A fort defends against nobody there, so the robot
builds forts only in a game with opponents. Alone, the robot now passes 24 of
24 tournament games of 30 minutes with 197 pillboxes and 76 deaths, against
187 and 72 for the racer, and 20 of 24 open games with 197 pillboxes and 91
deaths, against 183 and 87.

### The wall take

The classic guides take a pillbox from behind walls. In xbolo a wall stops 5
shells, a friendly pillbox 15, and after 4 hits a pillbox fires every 6
ticks while a tank fires every 13. So the robot puts one block next to the
pillbox, on its line of fire to the tank, and fires past it.

| Robot | Alone, tournament: pillboxes, deaths | Alone, open: pillboxes, deaths | Duels against the robot without walls, 10 and 30 minutes |
|---|---|---|---|
| Without walls | 197, 76 | 197, 91 | — |
| Two walls | 157, 72 | 159, 71 | — |
| One wall | 174, 66 | 192, 65 | −0.00 ± 0.16, +0.06 ± 0.22 |
| Now: one block on the tank's side, a carried pillbox when there is one | 180, 72 | 195, 69 | −0.01 ± 0.16, +0.03 ± 0.22 |

The games alone are 24 games of 30 minutes on Everard Island. Two walls cost
a second trip of the builder, and the second wall rarely fits a line that
the tank's own shells can pass. In small scenarios with one pillbox, the
block made the take 14% faster on open grass, and in one forest case the
first sortie killed the pillbox. A firing spot on the far side of the
pillbox made the tank drive past it, so the plan uses only spots on the
tank's side.

### Games against a person

Three games against a person with two or three robot players showed:

- **No shells.** The robots ran out of shells and then explored for 54 to
  85% of the game. Most of their bases were in the range of a neutral
  pillbox, so none was safe to refuel on.
- **Guarded bases.** The robots never attacked the person's bases, because
  the person's pillboxes covered them, and the brain attacked live
  pillboxes only when no base was left to take.
- **The person's play.** The person took a neutral pillbox in the first
  minute, put a pillbox down next to each base just captured, and carried
  pillboxes forward to cover attacks on the robots' bases.
- **Dropped pillboxes and builders.** A robot left a pillbox that it
  dropped at a death, and builders stayed where a river stopped their way
  back.
- **After the fixes.** In the next game the robot laid siege to the
  person's pillboxes 24 times and took two of them, but the sorties cost it
  much armour: 66 of its 113 hits came from pillboxes. The other robot lost
  all its bases, and a tank without bases has no shells in a tournament
  game.

The simulator and the robot players counted a pillbox that another tank
carried as carried by the player. In duels this made the pillbox counts too
high; now a pillbox counts as carried only when the player's tank carries
it.

## What changed

### Simulator and tests

- The engine's client and server can run in one process without the
  network, one tick at a time. The app works as before.
- `xbolo-sim` writes a trace, events, a summary, a map picture and frames.
  `run-scenarios.py` runs scenarios in parallel and compares results.
- Scenarios test one skill each: steering, corners, forest, rivers, boats,
  walls, hostile bases, pillboxes. `everard-island` and `everard-pills` test
  a real map. `generate-islands.py` makes random islands.
- The simulator counts base and pillbox captures and placed pillboxes, and
  it records the real fire interval of each pillbox, to test the robot's
  estimates.
- `--dump-tiles` prints the map that the player saw around a point.
- Opponent robots each run in their own process, and the first process
  relays the tank updates between them. Each opponent writes its deaths and
  lost armour. `duel.py` plays duels in both directions.
- A `hit` event records each hit on the tank, with the distances to the
  nearest enemy tank and to the nearest live pillbox that is not the
  player's. They show what likely fired.
- `--game-type` and the `gameType` of a scenario play open, tournament or
  strict games. `everard-tournament` plays Everard Island alone in a
  tournament game, and `everard-duel` is a tournament game now.
- The summary counts the ticks of movement on fast, grass, forest and slow
  terrain, and lists the slow tiles with the most movement.
- `duel.py` deletes the trace of each duel, because 256 traces take about
  1.6 GB.
- `arena.py` plays short fights to the first death between two robots in a
  walled square, in pairs of mirrored games. `tune-fight.py` searches for
  the constants of the classical fight controller there with a separable
  CMA-ES, and `train-fighter.py` trains the network of the network fight
  controller with an evolution strategy against a pool of opponents. Both
  need a robot built with `build-tuning.sh`.
- The trace records the builder while it is out of the tank: its status
  (`bs`) and its position (`bx`, `by`).

### Robot players

`xbolo-brain` runs the engine's network client in real time, as the app
does, and steps a robot on each tick. Each robot player is one process,
because the engine keeps one client in each process. The Robots menu of the
app has **Add Robot Player**: the app starts `xbolo-brain` from its bundle
with the address and the password of the current game. The running robot
players show at the end of the menu with a check mark, and choosing one
takes it out of the game. Each robot player records its game, with the true
positions of all tanks, under `~/Library/Application Support/XBolo/Robot
Games`.

### Robot interface

Version 3 follows the rule of the original Bolo brain interface: a robot
gets what a player sees, and nothing more. The new fields replace guesses:
the brain no longer scans 65,536 tiles on each tick to find bases and
pillboxes, and it knows which bases and pillboxes it has not seen.

### Brain

- **Steering.** Pure pursuit along the path, corner speeds from the turn
  radius on each terrain, and braking in time for corners and arrivals.
- **Danger.** The real pillbox range and cover, more danger for hot
  pillboxes and for a damaged tank, and refuel bases out of pillbox range.
- **Pillbox attacks.** Short sorties from the edge of the gun's reach, with
  an estimate of each pillbox's fire interval. See
  [ARCHITECTURE.md](ARCHITECTURE.md).
- **Walls.** Paths can go through walls, which the tank shoots to rubble.
- **Builder.** The builder puts captured pillboxes around friendly bases,
  off roads and off the tiles that the tank uses. It gets trees from forest
  next to the tank while the tank drives, because a tank spawns without
  trees in a tournament game. While the tank waits on a base, it builds
  roads and bridges on the slow tiles nearby that the tank crossed most.
- **Tank fights.** The brain aims where its shell meets an enemy tank, keeps
  3.5 to 5.5 tiles away, and attacks a hostile base only when no pillbox
  covers it.
- **Boats.** Paths can lead back to a boat and across the sea, landings go
  through rivers to keep the boat, and the builder builds a boat on a river
  when the tank needs one.
- **Exploration.** The brain explores only while bases or pillboxes are
  unseen, and it goes where the most unknown map is near.
- **Shells through a hostile base.** A shell explodes on a hostile base only
  while the base has 5 armour or more, and the estimate of a base cannot see
  the refuelling of its owner. Now the estimate (`HostileBaseArmour.swift`)
  keeps the shots at a base. A shell of the tank that shows inside the tile
  of the base or beyond it, on the line of a shot, sets the estimate to 4 or
  less. The tank then drives onto the base and stops firing at it. Measured
  against the earlier robot (HEAD 564e2a6): tournament duels, 128 seeds in
  both directions, -0.01 ± 0.14 bases held over the game; open duels
  +0.12 ± 0.12; four-player games, 64 seeds, +0.10 ± 0.05. Per game in 256
  tournament duels (A, B): hostile captures 7.74, 7.88; failed tries
  ("stops the tank") 2.19, 2.18; shells fired at bases, from the traces of
  the first seat, 21.3, 31.4. A shell passed a base 0.71 times per game in A
  (0.50 in open duels). The change saves about 10 shells per game and does
  not change the result in the simulator, where an estimate is rarely too
  high. The scenario `hostile-base-weak` (a base with 3 armour, map
  character `W`) tests the detection. Scenarios: 41 of 41 with the new one.
- **Refuelling over the bases.** The brain keeps the stocks of each friendly
  base with the tick of the sighting and estimates the stocks now
  (`BaseStocks.swift`). It chooses the base by the cost in ticks of the
  drive, the refuel time and the shortage that the base leaves
  (`RefuelPlanner.swift`). On a base that has nothing more to give, the tank
  goes on when it has armour 15 above the retreat armour and 10 shells, else
  it goes to a better base, else it stays. In 30-minute tournament games with
  the same robot in every seat, 16 seeds, first player (new, earlier):
  three players, share of the time in `refueling` 17.5% and 21.3% (last 5
  minutes 17.7% and 23.4%), bases held 4.05 and 4.05, deaths 11.4 and 8.3;
  four players, share 18.0% and 15.2% (last 5 minutes 16.7% and 15.9%),
  bases held 3.03 and 3.03, deaths 14.0 and 13.1. The simulator does not
  show the 75% of the real game, so the effect there is small. Tournament
  duels, 128 seeds in both directions: +0.16 ± 0.14 bases held over the game
  (606 and 589 deaths); open duels +0.13 ± 0.12 (636 and 665); against the
  robot with only the first change +0.04 ± 0.14; four-player games +0.10 ±
  0.06. Scenarios: 40 of 41. `everard-duel` seed 4 has 7 deaths, and the
  limit is 5: the deaths come on retreats and on bases, as in the
  earlier robot's other seeds, and the total deaths of the duels do not rise.
- **Safety.** No attacks on pillboxes near spawn points, a careful approach
  to bases on the coast, no refuelling on an empty base, more danger near
  the places where the tank died, and a hostile base that stops the tank
  closes for a minute.
- **Risk with opponents.** In a game with opponents, the tank retreats to
  refuel at 10 armour, not 15, and a damaged tank fears pillboxes at most
  twice as much as an undamaged one, not 8 times. A respawn gives full
  stocks after 3 seconds, so in a race for bases a long trip to a base or a
  long detour costs more than the risk of a death. Alone, the brain plays as
  before.
- **Blocked ways.** An enemy tank that stops the tank, for example on a road
  between walls or in front of a base, closes its tile to paths for 10
  seconds, so that the path goes around it. Before, two tanks could push
  against each other for minutes.
- **Base capture.** The brain estimates the armour of each hostile base
  (`HostileBaseArmour.swift`): 0 after a player takes the base from another
  player, 90 after a player takes it from neutral or when the brain sees it
  first, plus the refill, minus 5 for each shell that the tank fires at it.
  The tank drives onto a base with an estimate below 10, and also after 6
  hits, because the estimate can be too high. When the base obstructs the
  tank for 0.4 seconds, the tank shoots again. A base with an estimate below
  10 needs no shells, so the tank does not leave it for shells, and after a
  refuel the base choice prefers a weakened base. Before, a tank that shot a
  base down left it for shells and captured it only when it got stuck.
  Against the brain before: +0.90 ± 0.15 bases held in 256 tournament
  duels, +1.10 ± 0.13 in 256 open duels, and +0.47 ± 0.13 as the first of
  four players in 128 tournament games. Deaths rose by 5% in duels and by
  23% in four-player games.
- **Fire lines of friendly pillboxes.** A friendly pillbox fires at the
  nearest enemy tank in its range, and its shell hits each tank on the way,
  also our tank, and kills a builder that it passes (`shelllogic`,
  `shellcollisiontest` and `killpointbuilder` in `client.c`). In a real game,
  a robot stood on its base between its own pillbox and the person's tank,
  made the pillbox angry, and died of the pillbox's fire. The world model now
  keeps the segment from each live friendly pillbox to its target
  (`FireLines.swift`). The brain does not make a pillbox angry while the tank
  is within 1.5 tiles of a segment, a tank that waits on a segment moves off
  it, a retreat prefers a base off the segments, and the builder does not
  walk to a tile when its route comes within a tile of a segment. A fire
  line is rare in duels: in 256 tournament duels the brain left a line 1
  time, and it made a pillbox angry 10 times against 11 times before.
  Against the brain before, parts 1 and 2 gave -0.00 ± 0.13 bases held in
  256 tournament duels (554 deaths against 556) and -0.01 ± 0.12 in 256 open
  duels (624 against 628).
- **Builder safety on bases.** On a base, the builder put pillboxes down and
  repaired pillboxes without the check `builderIsSafe`, which the rules away
  from a base had. Both now use it, and it also looks at the fire lines.
  Before, a robot sent its builder to repair a pillbox in the line of fire,
  and the builder died.
- **A pillbox when an enemy tank is near.** A tank that dies drops its
  pillboxes with 0 armour, and the enemy takes them. A pillbox on the map
  has 15 armour and stays ours. So when the tank is nearly still, has a
  builder, a carried pillbox and 4 trees, and an enemy tank is 7.5 to 12
  tiles away, the builder puts one pillbox down 1 to 2 tiles from the tank,
  on a tile that has the enemy within 8 tiles, a clear line of fire, and
  the tank off the line (`nearEnemyPillSpot`). With the enemy nearer, about
  half of the builders died (4 of 8, and 5 of 7 in two tests), so the rule
  waits until the enemy is farther away. It is rare: 2 times in 256
  tournament duels.
- **The tree budget.** The tree stock of 12 and the reserve of 20 on a base
  are now one budget (`treeBudget`): 4 trees for each carried pillbox, 2 for
  each wall that the next pillbox take needs, 20 when a goal needs a boat,
  and 20 for roads and repairs, at most 40. A reserve of 20 and one of 12
  were even in duels (-0.06 ± 0.14 bases held in 256 tournament duels);
  the brain keeps 20, because roads, walls, boats and repairs all take
  trees. The trip for the trees of the
  carried pillboxes is now the first goal after a retreat or an escape, and
  the builder cuts forest on a base until the tank has the budget. While the
  tank carries pillboxes to put down (not the one blocker in quick
  expansion), it uses the careful risk profile and does not attack hostile
  bases. In 256 tournament duels, a dying tank dropped 9 pillboxes against 7
  for the brain before, and in 256 open duels 3 against 8.
- **Bases without a free tile.** On Everard Island, bases 4 (121, 123) and 6
  (139, 125) lie in a maze of walls and roads. The 20 tiles that are 2 to 3
  tiles from the base hold only wall and road, so `pillPlacementSpot` finds
  no grass, swamp, crater or rubble tile. A wider ring does not help,
  because the builder walks in a straight line and the walls stop it. The one
  tile that robot B used, (139, 122), was rubble from a shot wall, and
  the busy-tile rule then took it. The brain took the pillboxes to the fort
  base, found no tile there, and carried them. Now the delivery goes to the
  nearest other safe friendly base that has a free tile.
  Together, parts 1 to 5 give -0.02 ± 0.14 bases held in 256 tournament
  duels (545 deaths against 551), -0.02 ± 0.12 in 256 open duels (628 against
  637), and -0.02 ± 0.02 as the first of four players in 128 tournament
  games (260 deaths against 272). The 40 scenarios pass 40 of 40, and the
  brain before passes 39 of 40.
- **A pillbox tile at every base.** The game lets the builder put a pillbox
  on swamp, crater, road, rubble and grass, and on forest or river after one
  step. The step is a cut of the forest (the builder gets 4 trees), a bridge
  on the river (2 trees), or shots at a wall. The client does not let the
  builder put a pillbox on a damaged wall (`getbuildertaskforcommand` in
  `client.c`), although the server accepts it, so the tank shoots a wall 5
  times to rubble. A new
  `PillSpot` (a tile and its preparation) replaces the bare tile of
  `pillPlacementSpot`. The best tile is a plain land tile, then a road, then
  forest, river and wall, and within one kind the tile farthest from the other
  pillboxes. A tile does not count when its pillbox would close the way
  between the base and the rest of the map (`pillKeepsWayOpen`: a walk on
  foot from the base to a tile 6 tiles away, with the new pillbox and the
  live pillboxes as walls). The tiles that the tank crosses often are now a
  cost of 1 tile of spread for each crossing (6 at most) and not an
  exclusion. A base with no tile 2 to 3 tiles away takes a tile next to it.
  In `refueling` the tank shoots the wall of the chosen tile, and it gives
  the tile up after 8 seconds. `canPlacePill` also takes road, and
  `nearEnemyPillSpot` also needs the way out from the tank to stay open.
  Spots on Everard Island with the whole map known and no neutral pillbox
  (before: none for bases 0, 2, 4, 5 and 6): base 0 (129, 104) a bridge on
  the river at (129, 102); base 2 (86, 110) the road at (88, 110); base 4
  (121, 123) the wall at (124, 123), which the tank shoots, then 3 more
  walls next to the base; base 5 (108, 124) a bridge at (108, 122); base 6
  (139, 125) the wall at (139, 122), then 3 more next to the base. Bases 1,
  3, 7, 8, 9 and 10 keep their plain tiles. Measured against the earlier
  robot (HEAD 74ae80b, same logs), the same seeds in both directions:
  tournament duels, 128 seeds, +0.02 ± 0.14 bases held over the game (597
  deaths against 606), open duels +0.00 ± 0.13 (684 against 671), four-player
  games, 64 seeds, +0.01 ± 0.01; 41 of 41 scenarios (the earlier robot
  passes 40: `everard-duel` seed 4 had 7 deaths). Pillboxes are rare in these
  games: A put down 30 and B 27 in 256 tournament duels. The test
  `everard-pills` as a tournament duel (30 minutes, 64 seeds in both
  directions) gives more: +0.14 ± 0.31 bases held, 902 deaths against 941. A
  (B) made 131 (105) tries to put a pillbox down, 2 (0) failed, 13 (0) were
  bridges, 8 (0) were shots at walls, 0 (0) were cuts of forest, and 3 (23)
  went to another base because the fort base had no tile. Of the first
  player, the friendly pillboxes within 4 tiles of a friendly base at the end
  were 0.161 (0.119) for each base. In 16 games of 30 minutes with 3
  players and the same robot in every seat (first player, new and earlier):
  bases held 4.14 and 4.05, bases at the end 4.56 and 4.00, deaths 11.0 and
  11.4, friendly pillboxes at the end 6 and 6 in the 16 games. The change
  needs pillboxes to matter: with 7 pillboxes in 16 long games, it does
  not show in the bases. The forest cut did not happen in these games. Two
  small maps tested it (a base in forest, and a base in river): both place
  a pillbox.
- **Pillboxes that cover a friendly base, and the firing spot.** In a
  tournament game of 47 minutes against a person, two robots took 1
  pillbox each, and the person took 11 of 16. In 24 games of 30 minutes with
  3 robots, the earlier brain started 340 attacks on pillboxes, and gave
  185 up with "no firing spot" (54%). Of its 69 sorties, 40 ended because a
  hit pushed the tank out of the reach of its gun, with 26.6 armour left and
  7.7 on the pillbox, and 10 ended at once with 39.5 armour left because the
  tank lost its clear line for a moment. "Out of range of pillbox N" is only
  the message at the end of a sortie. The firing spots lie at 6.3 to 7 tiles,
  at the edge of the 7 tiles of the gun, so one hit (0.5 to 1 tile) is
  enough. The brain now: (1) takes a live pillbox that covers a friendly
  base before the other live pillboxes, after the bases and the
  exploration (`guardPillTarget`); (2)
  drives back in after a hit and fires on, down to 20 armour, and drives
  back to the spot for half a second when it loses the line; (3) looks for
  a way to a firing spot before it picks a pillbox (`attackWay`): a plain
  spot, a spot behind forest or walls that cost at most 6 shells
  (`FiringSpots.swift`), or the wall take, and it picks the cheapest
  pillbox with a way, so that a pillbox without a way is not a target; (4)
  does not use a tile that the player has not seen as a firing spot or as
  room behind it; (5) lets a siege of an enemy's pillbox wait while a
  neutral pillbox is ready; (6) refuels under a calm pillbox that covers a
  base while the tank lacks 35 armour or 20 shells, and leaves as soon as it
  has them; (7) plans a path to the other base at once when a retreat finds
  no path (before, two blocked bases cost two full searches in each step,
  and one game of 30000 steps took more than 8 minutes). In a game with
  opponents, (1) and the ways behind cover and walls need 2 minutes
  without an enemy tank within 30 tiles. Measured against the earlier brain
  (HEAD 3aa3248) on the same seeds, both directions: tournament duels, 128
  seeds, -0.09 ± 0.15 bases held (579 deaths against 608); open duels
  -0.12 ± 0.12 (672 against 679); four-player games, 64 seeds, -0.07 ± 0.04
  (270 against 269); 30-minute tournament duels in `everard-pills`, 64
  seeds, +0.14 ± 0.29 (816 against 1048), with 1.28 against 1.09 pillboxes
  captured by the first player and 0.92 against 0.67 friendly pillboxes at
  the end; 16 games of 30 minutes with 3 players and the same brain in each
  seat, bases held 3.79 against 4.14 (-0.34 ± 0.36), at the end 4.12 against
  4.56, deaths 11.9 against 11.0, friendly pillboxes at the end 9 against 6
  in the 16 games. Alone on Everard Island for 60 minutes in 24 games each:
  all bases after 4.7 minutes in tournament games and 4.5 in open games (as
  before), pillboxes held at 30 and 60 minutes 9 and 15 (before 8 and 10),
  deaths 101 and 112 (79 and 79), and the take times of the 4 takes are the
  same. 43 of 43 scenarios pass, with the two new ones `pill-covers-base`
  and `pill-behind-forest`; the earlier brain passes 41 of 41 and fails
  these two. In the 30-minute duels, A (B) gave up 6 (437) attacks and made 523
  plain spots, 32 through cover and 213 wall plans (184); deaths while
  attacking pillboxes were 29 (14). In the 10-minute tournament duels A (B)
  gave up 1 (292) attacks. A sortie now ends at 20.4 armour on average, and
  the pillbox keeps 6.5 armour (before: 7.7).
  What failed on the way, as bases held over 64 to 128 tournament duels of
  10 minutes: the pillbox that covers a base as the first goal, before every
  base, with no wait for enemy tanks: -2.27 ± 0.20, and 13.5 minutes alone to
  hold all bases (4.7 before); with a wait of 30 seconds for enemy tanks
  -1.22 ± 0.20, of 1 minute -0.40 ± 0.21, of 2 minutes -0.03 ± 0.20 (the
  deaths came from tanks that came back from a sortie with 10 to 20 armour).
  After the neutral bases but before the exploration: 7.2 minutes alone to
  hold all bases. After the exploration, with no wait: -0.25 ± 0.15 and, in
  30 minutes, -0.59 ± 0.29 with 1.62 against 1.19 captures. The gate is a trade: with it, the brain starts the new pillbox
  work rarely against a robot that hunts (guard picks: 17 in 256 tournament
  duels, 166 in 128 duels of 30 minutes, 4 in 48 robot games with 3 players),
  and it costs no bases. The ways through cover took 9 of 127 spots in the
  tournament duels and 32 of 555 in the long duels. Not done: the builder
  that cuts forest on a firing spot (the ring of the pillboxes of Everard
  Island has none), a boat or a bridge for a pillbox in water, and the angry
  pillbox that clears a wall fast.
- **Retreat, fight and flight against an enemy tank.** In a tournament game
  of 47 minutes against a person, each robot died 14 times, and 11 of the 14
  deaths of one robot came during a retreat or on a base, with 0 to 10
  armour and the tank of the person 2 to 8 tiles away. The retreat at 10
  armour was tuned in robot duels, where the enemy chases less. In 256
  tournament duels of the earlier brain (HEAD 1b2c61a, robot against robot),
  67% of the deaths came in the state `retreatingToRefuel` (397 of 596 for
  each robot), 21% in `refueling`, and 3% in `fightingTank`. The brain now:
  (1) keeps the armour of each enemy tank from the hits of its own shells
  (`EnemyWatch.swift`: 40 for a new tank, 5 less for each hit, and a tank
  out of sight for 6 seconds counts as new); (2) raises the retreat armour
  when an enemy tank within 8 tiles comes towards the tank at 0.3 tiles a
  second or more and is stronger (`FightOrFlight.swift`): to the armour of
  the hits that the way to the base costs (0.25 hits for each second, a
  robot hits about 0.14 and a person more), one hit more, and at most 20,
  and it keeps 10 or 15 with no such enemy; (3) fights when it can take as
  many hits as the enemy and has 2 shells for each hit that the enemy can
  take, also during a retreat and with less than 20 armour, and also when it
  has the shells and a clear shot and the way to the base costs as many
  hits as it has left; (4) adds a cost to the choice of the refuel base and
  to the path of a retreat for tiles near enemy tanks; (5) hides in deep
  forest within 7 tiles, for at most 10 seconds, when an enemy tank hunts
  the tank and the base is more than 12 tiles away
  (`BaseCollectorBrain+Hiding.swift`); (6) fires from a base at an enemy
  tank for 3 seconds after a hit; (7) keeps 5 more armour in a pillbox
  sortie for the way home, and drives back in only when its armour covers
  the hits of the drive, which depend on the fire interval of the pillbox
  from the pillbox heat, and of the way out.
  Measured against HEAD 1b2c61a on the same seeds, both directions
  (difference per game of the bases held, ± the standard error; deaths of
  the new robot against the old one): tournament duels, 128 seeds each of
  the seeds 101 to 228 and 229 to 356: -0.23 ± 0.14 and -0.02 ± 0.14 (522
  against 624 deaths, and 571 against 670); open duels: -0.23 ± 0.12 and
  -0.09 ± 0.11 (653 against 736, and 691 against 760); four-player games,
  64 seeds: -0.14 ± 0.10 (214 against 250); 30-minute tournament duels in
  `everard-pills`, 64 seeds: -0.40 ± 0.26 (885 against 947), with 1.00
  against 1.47 pillboxes captured by the first player; 16 games of 30 minutes
  with 3 players and the same brain in each seat: bases held 3.86 against
  3.79 and 3.94 against 4.12 at the end, 516 deaths against 521 in all
  seats, 0.81 against 0.69 pillboxes captured; alone on Everard Island for 60
  minutes, 24 games each: deaths 79 and 80 (tournament and open, before: 101
  and 114), all bases after 4.7 and 4.5 minutes (as before), pillboxes held
  at 30 and 60 minutes 7.5 and 15 in a tournament game (before 9 and 15) and
  8 and 15 in an open game (9 and 15), and the 4 take times as before; 43 of
  43 scenarios pass. Deaths in the 256 tournament duels of the seeds 101 to
  228, new against old: retreating 254 against 456, refuelling 107 against 96,
  attacking pillboxes 0 against 4, fighting 122 against 20, other 39 against
  48, 4 against 5 with carried pillboxes. The hits that a tank takes during a
  retreat fell from 7.9 to 6.3 for each duel (open: 7.8 to 5.5). In the
  duels, the first player of the new brain took 0.20 against 0.21 pillboxes
  (tournament) and 0.30 against 0.24 (open). In the 30-minute duels, deaths
  while attacking pillboxes were 4 against 16.
  What this shows. The deaths during a retreat halve, and the deaths in
  fights rise by about as much, so the total falls by 10% to 15% in duels
  and 14% in four-player games. The deaths on a base do not fall: in 11 of
  the 14 deaths on a base that the traces of 48 tournament duels show, the
  enemy tank stood within 1.4 tiles of the tank, and in 9 the tank had 2
  shells or fewer, so it could not fire back (in a tournament game the shells come from bases
  only). The bases held fall by about 0.1 to 0.2 in duels: the tank
  starts 1 retreat in 4 more often (2226 against 1781 retreats in 256 open duels),
  and it spends about 3% more of the game on a base and 2% more on the way
  to one. The 30-minute games with 3 players show no
  loss, but their error is about 0.35 bases. A retreat at a higher armour is a
  trade: it costs bases in duels, where the enemy robot chases little, and it
  is meant for a person who chases.
  What failed on the way, as bases held over 128 tournament duels of the seeds
  101 to 228 (before the final constants): the first version (0.5 hits for each
  second, at most 30 armour, enemy tanks within 11 tiles): -0.23 ± 0.13,
  -0.38 ± 0.13 without the fights (the raise of the retreat armour alone
  costs time and saves 5% of the deaths), and -0.01 ± 0.14 without the raise, with
  543 against 641 deaths; fights with no limit on the shells (a tank on a
  base that fires at each enemy tank in sight) burned the shells that a base
  refills slowly, and 16 games of 30 minutes with 3 players spent 27.5% of
  the time in `refueling` against 17% and held 3.74 against 3.79 bases, so the
  tank fires from the base only after a hit; without the fights that start
  because the way to the base costs too much, deaths fell to 493 against 583
  and the bases to -0.28 ± 0.14 (-0.33 ± 0.12 in open duels), so these fights
  stay; hiding in forest made no difference (-0.06 with and without it, in
  256 duels; it hid 82 times in 256 duels), and the paths and the choice of
  base with a cost for enemy tanks made no difference either (-0.17 against
  -0.23). A retreat that ends a sortie with nothing left dies on the first
  hit of the way home: with a reserve of 5, 10 and 15 armour for the way home,
  24 games alone of 60 minutes gave 79, 60 and 25 deaths in a tournament game
  (before 96) and 15, 10.5 and 3 pillboxes held at 60 minutes. A reserve of 5
  keeps all of the pillboxes at 60 minutes, but in the 30-minute pillbox
  duels it cut the captures by about 30% (1.00 against 1.47 per game).
  Pillboxes protect bases, so the brain keeps no reserve (0). Measured with
  0 against the brain before (HEAD 1b2c61a): -0.18 ± 0.14 bases held in 256
  tournament duels (536 against 624 deaths), -0.35 ± 0.27 in 128 pillbox
  duels (933 against 966 deaths, 71 against 68 friendly pillboxes at the
  end), and alone on Everard Island 96 and 103 deaths with 15 pillboxes at
  60 minutes.
- **Chase rate of each enemy tank.** The retreat raise of the entry before
  used 0.25 hits a second for every enemy, and it cost bases against robots.
  The brain now measures the rate for each enemy tank (`ChaseWatch.swift`).
  It reads only what a player sees: a fall of the armour by 5 while a shell
  ends its flight at the tank (or still flies through it, because the game
  state lists a shell for one tick after the hit), the line of that shell
  followed backwards, the visible enemy tanks in gun range and the hostile
  pillboxes in their range. A hit that follows no shell (a tank or a pillbox
  within 1.6 tiles fires a shell that starts and ends its flight between two
  game states) goes to the nearest of them. A chase is the time in which an
  enemy tank is within 11 tiles and does not move away, and the tank does not
  fight back. The rate of each enemy is its hits for each second of chase, from
  a prior of 0.25 with the weight of 6 seconds, and the evidence fades with a
  time constant of 180 seconds. Check of the sources against the engine events
  (128 tournament duels, 2 robots): the robot logged 2982 hits by tanks, 1890
  by pillboxes and 221 from no visible source, and the engine events had 2749
  hits with only a tank in range, 1907 with only a pillbox, 274 with both and
  54 with neither. The measured rate of a robot that chases a robot is 0.263
  in tournament duels (7499 hits in 28492 seconds of chase) and 0.163 in open
  duels (4639 in 28541), so the 0.25 of the entry before was the rate of a
  tournament duel, and the raise for it was the cost of retreating early
  against an enemy that hits as the profile expects. The retreat armour is now
  the armour of the profile plus 5 for each hit that the way to the base costs
  at the rate above 0.25 (at most 20), with the rate of all hunters together.
  A robot that hunts alone keeps the armour of the profile: in 768 duels of
  each game type, the retreat armour at a retreat from a hunter was on average
  11.1 against the profile 10.0 in tournament games (raised in 18% of 1819
  retreats, mostly by a fraction of a hit that does not change the integer
  armour at which the tank retreats) and 10.5 in open games (7%). The caution of the paths and of the
  choice of the refuel base to keep away from enemy tanks (4 and 3 tiles of
  cost for each tile within 7 and 9 tiles) scales the same way: 0 when the sum
  of the measured rates of all opponents is 0.25 or less, and 1 at 0.5 or
  more. So a duel against a robot has the plain retreat, a game with 3 robots
  has the full cost, and a person who hits twice as often as a robot has the
  full cost.
  What costs bases in the entry before. The knobs of the entry before (all off:
  the same games as HEAD 1b2c61a, bit for bit) were switched off one by one in
  128 tournament and 128 open duels (seeds 101 to 228); the rows give bases held,
  deaths, and the share of the time in `retreatingToRefuel` of the new robot
  against the old one in the tournament games:
  all rules (excess raise): -0.07 and -0.20, 579 and 681 deaths, 18.5% against
  16.6%; without the fights (as strong, and flight costs too much): -0.18
  and -0.20, 553 and 603, 18.9% against 17.0%; without hiding: -0.08 and -0.18,
  576 and 674, 18.0% against 16.9%; without the keep-away paths and base cost:
  0.00 and -0.14, 604 and 713, 16.8% against 16.5%; without the fire from a
  base: -0.09 and -0.18, 581 and 675; without the pillbox sortie reserve:
  -0.06 and -0.19, 577 and 691. The keep-away cost adds 1.6 points of time in
  `retreatingToRefuel` in tournament duels, and 4.5% fewer deaths (57 of 1260)
  are its gain. The fights add no time and do not cost bases, and they move
  deaths from the retreat to the fight. The other rules make no difference in
  duels. Each row is one set of seeds, so a difference of 0.1 bases is not
  certain: the standard error is 0.12 to 0.15. With the
  raise at 0.25 for every enemy, the retreats were 21% more often in open
  duels (8.61 against 7.10 for each game in 768 games); with the measured rate
  they are 10% more often (7.88 against 7.14). In four-player games (64 seeds,
  first player against 3 old robots, deaths of the first player against 250
  of the old robot) the keep-away cost and the raise cut the deaths: the entry
  before 221 deaths and -0.15 ± 0.10, the same rules with the rates of one
  robot 282 and -0.20 ± 0.09, with the cost scaled by the number of opponents
  241 and -0.07 ± 0.10 (then 259 against 285 and +0.03 ± 0.09 on the seeds
  165 to 228), and the entry before 249 against 285 and -0.06 ± 0.10 there.
  Measured against HEAD 1b2c61a with the final rules (bases held, difference
  per game ± the standard error; deaths of the new robot against the old
  one): tournament duels, 128 seeds each of the seeds 101 to 228, 229 to 356
  and 357 to 484: -0.01 ± 0.14, -0.03 ± 0.14 and +0.06 ± 0.14 (all 768 games
  +0.01 ± 0.08; 1827 against 1985 deaths); open duels: -0.14 ± 0.12, -0.04
  ± 0.12 and +0.02 ± 0.12 (all 768 games -0.05 ± 0.07; 2198 against 2270
  deaths). The entry before on the same seeds, all 768 games: -0.14 ± 0.08
  (1667 against 1951 deaths) in tournament and -0.12 ± 0.07 (2043 against
  2171) in open duels; paired by seed, the new robot holds 0.11 ± 0.03 bases
  more than the entry before in all 1536 games. Deaths of the new robot in
  tournament duels by state (all 768 games): retreating 984, refuelling 298,
  fighting 393, attacking pillboxes 12, other 140 (the entry before 824, 307,
  367, 17, 152). Retreats for each game against the old robot: 8.57 against
  8.56 (tournament) and 7.88 against 7.14 (open); the time in
  `retreatingToRefuel` 17.4% against 16.9% and 13.3% against 13.1% (the entry
  before 18.8% against 16.8% and 14.5% against 13.9%). Four-player games, 64 seeds
  (128 games) each of the seeds 101 to 164 and 165 to 228: -0.02 ± 0.07 (500 against 535
  deaths; the entry before -0.11 ± 0.07 and 470 deaths). 30-minute tournament
  duels in `everard-pills`, 64 seeds twice: -0.01 ± 0.27 and +0.28 ± 0.28 (896
  against 973 and 904 against 1087 deaths; 1.50 against 1.48 and 1.66 against
  1.22 pillboxes captured by the first player; the entry before -0.35 ± 0.27
  and -0.32 ± 0.27, 933 against 966 and 914 against 1008 deaths). 16 games of
  30 minutes with 3 players and the same brain in each seat, seeds 101 to 116:
  3.91 bases held for the first player against 3.79 for HEAD 1b2c61a and 3.98
  for the entry before, and 535, 521 and 501 deaths in all seats. Scenarios:
  42 of 43 pass (`everard-duel`, seed 4, 6 deaths where 5 are the limit; the
  entry before and HEAD 1b2c61a pass), and 24 of 24 islands pass.
  The deaths are the price: against the robot of HEAD 1b2c61a the new robot
  dies 5% less in duels and the entry before 10% less, and each 1% of deaths
  that a keep-away rule or the raise saves costs about 0.013 bases in duels.
  The goal of bases held at least as at HEAD 1b2c61a holds (-0.02 ± 0.05 in
  1536 duels, -0.02 ± 0.07 in four-player games, +0.13 ± 0.19 in pillbox
  duels), and the goal of deaths at most as in the entry before does not: 4025
  against 3710 in the 1536 duels, the cost of the bases that the entry before
  lost. Against an enemy that hits more often the brain retreats earlier. No
  robot in the simulator hits more often: hunters that engage at 11 tiles, that
  fire with a wide aim at 1.3 to 2.4 tiles or that fight at 5 armour land 0.24
  to 0.28 hits a second on the new robot, and a new robot without shell dodging
  0.22 to 0.28. So the response was tested, with the build before the last two
  changes (the same raise), with a robot that counts each hit on it three times (64 tournament duels each; the rows show the share of
  hunter retreats with a raised retreat armour, the mean retreat armour, and
  the mean armour at the start of the retreat): against HEAD 1b2c61a, 22% and
  11.3 and 10.3 for the normal count against 48% and 14.3 and 11.9 for three
  times; against the hunter that engages at 11 tiles 27%, 11.9 and 10.8 against
  44%, 13.8 and 11.9. The entry before retreated at 14.9 to 15.3 armour from
  every robot. A real person was not tested.
- **The explore loop.** A game lists a base or a pillbox that the player
  has not seen until the player sees it, so a target that the tank cannot
  reach kept the brain in a loop. The tank chose a place that no path led to
  ("Path FAILED"), noted its chunk, chose the next place, and so on through
  all the chunks. Then it cleared the notes, waited 1 minute and started
  again. In a real game of 47 minutes against a person, one robot spent 47%
  of the time in `exploring` and logged "Nothing more to explore" 6 times.
  Now `ExplorationMemory` keeps the chunks that the tank could not reach for
  3 minutes, and the brain does not clear them. A round on foot that finds
  nothing is followed by one round with a boat. After that round the brain
  stops its search for unseen targets (`reachableMapSeen`), until the tank
  gets a boat (not at a spawn). In a game with opponents, the brain then
  visits the place that the tank saw longest ago, at least 5 minutes, as its
  last goal before it parks. It chooses its goal again each second during such
  a visit, so any other goal that is useful comes first. A base that an enemy
  tank came near, as the place to wait on, held fewer bases (3.58 against 3.91
  in 16 games of 30 minutes with 3 players), so the idle tank still waits on
  the base with the lowest refuel cost. Measured on a map with a base that no
  path reaches (an island 45 tiles away, 30 minutes alone): the brain wrote
  "Nothing more to explore" 28 times and spent 8.5% of the time in `exploring`
  before; now it writes 2 lines and spends 1.1%. In 16 games of 30 minutes
  with 3 players on Everard Island (the same brain in each seat), the first
  player spent 5.1% of the time in `exploring` and 5.4% in `scanning`, against
  5.7% and 8.6% for HEAD c023792, and held 3.91 bases against 3.91, with 11.0
  against 11.1 deaths. On Training Barrage alone, the time in `exploring` went
  from 10.6% to 7.4%. A real person was not tested, so the 47% is not
  reproduced in the simulator.
- **A death refuels the tank.** A dead tank comes back after 300 ticks at one
  of the starts of the map. A new tank has 40 armour in each game type. It has
  40 shells, 40 mines and 40 trees in an open game, and 2 shells for each
  neutral base, no mines and no trees in a tournament game (`client.c`,
  `spawn`). A robot may not read the game type, so `RespawnModel` learns from
  the shells that the tank has at each spawn, the first one included: 20 shells
  or more mean that a death refuels. For a tank that carries no pillbox the
  brain compares a trip to the nearest friendly base (the drive, the refuel and
  the drive back) with a death (300 ticks and the drive from the likely start,
  which the model weighs as the game does). The death counts when 1.5 times its
  cost plus 150 ticks is less than the trip, or when the map has no friendly
  base. Then the tank does not retreat, a pillbox attack needs no base, and a
  sortie goes on at any armour. A tank without shells waits in the fire of the
  pillbox, and takes another pillbox after 5 seconds without a hit. A tank
  that carries a pillbox keeps the careful rules. On a map with no friendly
  base, the builder puts a carried pillbox down next to the tank.
  The causes on Training Barrage (12 neutral pillboxes, 4 pillboxes of the
  player, no base): (1) `pickTargetPill` needed a safe friendly base, so the
  tank took none of the 12 pillboxes and parked; (2) with a base rule removed,
  the tank could attack once, and then it needed 35 armour and 20 shells,
  which only a base gives, so it parked for the rest of the game; (3) a
  captured pillbox stayed in the tank, because the builder put pillboxes down
  only at a base, and a tank that carries a pillbox may not attack;
  (4) a tank without shells stood still for the rest of the game in front of a
  pillbox that did not hit it, for example because the wall of an earlier
  attack stood between them; (5) a sortie that stops at 15 to 30 armour has no
  base to go to, and the pillbox cools while the tank waits. Measured by
  `benchmark.py` (4 seeds, neutral pillboxes held at 10, 20 and 30 minutes):
  37, 48 and 48 of 48 against 0, 0 and 0, with 51 deaths against 0. The first
  capture comes at about 3 minutes. The other parts: Everard Island alone, 60
  minutes, 24 seeds, the same as HEAD c023792 in tournament games (4.7 minutes
  to hold all bases, 96 deaths) and in open games (4.5 minutes, 103 deaths);
  `Takes`: the captures come after 0.8, 1.2 and 1.1 minutes against 2.2, 1.5
  and 2.0, with 1 death in each (before 0), and `take-two` takes a second
  pillbox after 5.6 minutes (before none); 43 of 43 scenarios pass
  with 38 deaths (HEAD c023792: 42 of 43 and 40; `everard-duel` seed 4 has 6
  deaths there), and 24 of 24 islands with 14 deaths. Duels of 256 games on the
  seeds 101 to 228 and 229 to 356, bases held over the game, difference per
  game ± the standard error, and the deaths of the new robot against the old
  one: tournament +0.06 ± 0.14 (708 against 704) and +0.04 ± 0.13 (710 against
  693); open +0.10 ± 0.12 (883 against 867) and +0.02 ± 0.12 (970 against
  934). Four-player games, 64 seeds: tournament -0.04 ± 0.07 (267 against 264
  deaths), open +0.09 ± 0.05 (440 against 409). A first version that took
  the death as a refuel at once (no factor, and only the nearest base that no
  pillbox covers) broke 3 scenarios and 2 islands with up to 24 deaths: on
  `island-16` the tank heated a pillbox next to its start with sorties that
  ended in death, and it died at each respawn in its boat. It also died in
  `guarded-base`, where a friendly base was under the fire of one pillbox. Not
  tested: a game against a person, and a tournament game on Training Barrage
  (the tank spawns there without shells, and no base gives any).
- **Fight controllers.** A fight controller (`FightController`) now
  controls the tank in a fight. The classical controller has the rules from
  before, with its constants in one value (`FightParameters`). With these
  values it plays exactly as before: 128 tournament duels gave the same
  deaths and bases to both robots (341 and 693), and the 43 scenarios gave
  the same captures and deaths. The network controller
  (`NeuralFightController`) adds the outputs of a small network to the choice
  of the classical controller, so a network with zero outputs plays like the
  classical controller: 24 arena fights gave the same wins, shells and hits.
  Only a tuning build loads a network. A search for the classical constants
  found values that won about 90% of arena fights, but they did not hold
  more bases in full games (see the rejected changes). In the arena, a
  network that always brakes in a fight won 48 of 48 games against those
  tuned values, so one opponent in the arena rewards one trick.
- **The builder stays with the tank.** While the builder is out, the tank
  waits when the builder is more than 4 tiles away, when it cannot walk to
  the tank, and before the tank goes on water. The tank fetches a builder
  that cannot walk to it for 2 seconds, and a fetch may take twice the usual
  time of its path. The tank does not wait in a fight, an escape, a sortie
  under fire, a retreat from an enemy tank, in the range of a hostile
  pillbox, or for a builder in such a range, and it waits 30 seconds at
  most. In a game against a person, the builder stood at the coast for 12
  minutes: the brain sent it for trees as the tank set off by boat, and each
  fetch by sea stopped after 30 seconds. In 128 tournament duels, the
  outings of the builder over 60 seconds fell from 34 to 1 (a builder that
  came down by parachute in the range of two neutral pillboxes), and the
  time more than 8 tiles from the tank from 81 to 8 minutes. Duels of 256
  games, bases held over the game, difference per game ± the standard error,
  and the deaths of the new robot against the old one: tournament
  +0.05 ± 0.13 (751 against 747), open -0.02 ± 0.12 (953 against 931). A
  first version gave +0.12 ± 0.16 in 128 pillbox duels on `everard-pills`.
  Everard Island alone: all bases after 4.9 minutes in tournament games
  (before 4.7) and 4.5 in open games (4.5), and 9.0 and 10.0 pillboxes at
  30 minutes (8.0 and 9.5). Training Barrage: 38, 48 and 48 pillboxes at 10,
  20 and 30 minutes (37, 48 and 48). 42 of 43 scenarios pass:
  `everard-pills` seed 4 has 6 deaths, over its limit of 5, all in pillbox
  sieges with the builder in the tank.
- **Structure.** The brain is in seven files: the state machine, and one
  file each for exploration, pillboxes, fights, the builder, walls and
  boats.

### Engine fixes that change normal play

These fixes change the game in the app too:

- **Chat.** A chat message of 256 bytes or more made the server disconnect
  the player. The client now cuts the text.
- **Pillbox heat.** A hit on an owned base heated the allied pillboxes near
  it, but the server then limited the interval of pillbox −1, outside the
  array. So it wrote outside the array, and the interval of those pillboxes
  could fall below the minimum.
- **Builder default.** A robot command asked the builder for a tree at tile
  (0, 0) by default. It did nothing, but the default is now no task.

The engine does not count kills: `client.kills` stays 0, also in the app's
status panel. This report does not change that.

## What hits the tank

In 128 duels of the robot with the retreat at 10 armour against the robot
with boats and repairs, the `hit` events show these sources of the 5,327
hits on the robot:

| Source | Share of hits |
|---|---|
| A pillbox, with no enemy tank near | 54.5% |
| An enemy tank, with no pillbox near | 38.4% |
| Both near | 4.5% |
| Neither near, or a mine | 2.7% |

The largest groups are pillbox hits on the way to a base (27% of all hits),
tank hits during a retreat (14%) and tank hits in a fight (12%). Most
pillbox hits on the way to a base come from 1 to 4 tiles: the paths pass
near pillboxes, because the danger cost of a path is low at full armour.

## Decisions

- **No neural network yet.** The classical brain improves fast with the
  simulator, and each fault so far was a clear bug or a wrong model of the
  game. A learned part is worth it only for a skill where hand-written rules
  stop improving, such as fights between tanks.
- **Sorties for pillboxes.** A lone tank cannot kill a full pillbox in one
  fight, and a turn away under fire costs more than the fight. So the tank
  fires from the edge of its reach and lets the hits push it out.
- **Pillboxes against deaths.** More aggressive sorties capture more
  pillboxes and die more: about one more pillbox for each more death at the
  margin. The brain keeps at most 30 armour for the way out, between the
  two ends.
- **The simulator records hidden values.** The fire interval of a pillbox
  and the source of a hit are in the events only to test the robot. The
  robot does not get them.
- **Duels both ways, against more than one robot.** One change helped
  against one earlier robot and hurt against another: closing all hostile
  bases to paths. So each duel change is tested in both directions against
  two earlier robots.
- **Speed before safety in duels.** In duels, a robot that spends less time
  on the way to bases holds more bases, even when it dies more. A retreat
  at 10 armour holds more bases, and a retreat at 20 holds fewer. A higher
  danger weight for paths saves armour but holds fewer bases, and a lower
  highest factor for a damaged tank holds more.
- **Two risk profiles.** Alone, the faster profile costs deaths: the factor
  of at most 2 gave 10 deaths against 5 in 8 games of 10 minutes on Everard
  Island, and 3 runs broke their limits of deaths. Without opponents, time
  counts less, so the brain takes the faster profile only when a player
  who is not an ally is in the game. The retreat at 10 armour alone made no
  clear difference: 59 deaths against 57 over all the sets without
  opponents.
- **Tournament games for duels.** People mostly play tournament games, so
  duels test tournament games. The scenarios stay open games, because some
  of them have no trees or no base to refuel on.
- **Roads for time, not for duels.** In 24 tournament games of 30 minutes
  alone on Everard Island, roads and trees on the way captured all bases 8%
  sooner, 187 pillboxes against 177, and put 143 pillboxes down against 124,
  with 72 deaths against 81. In open games they made no difference to the
  captures, with 87 deaths against 75, about one standard error. In duels
  they made no clear difference.
- **Alone against duels.** A change must not lose in duels, because a real
  game has opponents. The explorer that goes where the most unknown map is
  near made Everard Island 21% faster alone and made no clear difference in
  duels, so it is in the brain.

### Rejected changes

Each line is 256 duels on the same seeds against the robot with boats and
repairs. The first group changes the robot before the retreat change, whose
own result is +0.16 ± 0.19 bases per game and 557 deaths. The second group
changes the robot with the retreat at 10 armour, whose own result is
+0.39 ± 0.18 and 619 deaths.

| Change | Bases held, difference per game | Deaths |
|---|---|---|
| Stop to top up on a friendly base on the way | +0.06 | 577 |
| Turn to dodge shells from behind | −0.06 | 545 |
| Danger weight 1 for paths, not 2 | +0.24 | 627 |
| Danger weight 1.5 | +0.20 | 606 |
| Danger weight 4 | −0.21 | 553 |
| Danger weight 6 | −0.33 | 491 |
| Explore for unseen bases only | +0.16 | 551 |
| Leave a base at 30 armour and shells, not 38 | +0.04 | 600 |
| Retreat at 20 armour | −0.43 | 588 |
| Retreat at 15 armour in pillbox range, else 10 | +0.15 | 617 |
| Retreat at 5 armour | +0.51 | 613 |
| With retreat at 10: fight from 15 or 25 armour, not 20 | +0.37, +0.39 | 615, 630 |
| With retreat at 10: start fights at 8 tiles, not 6.5 | +0.37 | 613 |
| With retreat at 10: a covering pillbox costs 20 or 80 tiles, not 40 | +0.41, +0.38 | 623, 619 |
| With retreat at 10: attack a base down to 1 shell, not 5 | +0.40 | 555 |
| With retreat at 10: start sorties at 25 armour, not 35 | +0.38 | 617 |
| With retreat at 10: choose the target base by path cost | +0.20 | 585 |
| With retreat at 10: a damaged tank fears pillboxes at most 4 times as much | +0.47 | 626 |
| With retreat at 10: a damaged tank fears pillboxes as much as an undamaged one | +0.58 | 705 |

With the faster profile, whose own results are +0.64 ± 0.18 on seeds 101
to 228 and +0.83 ± 0.18 on seeds 229 to 356:

| Change | Bases held, difference per game | Deaths |
|---|---|---|
| Danger weight 1 for paths, not 2 | +0.47, +0.66 | 669, 729 |
| Retreat at 5 armour, not 10 | +0.73, +0.92 | 692, 717 |

In tournament duels, against the robot with roads before each change:

| Change | Bases held, difference per game | Deaths |
|---|---|---|
| Attack a hostile base only with 12 shells, when there is a base to refuel on | −0.05 | 460 |
| The same with 18 shells | +0.04 | 479 |
| Leave a base without waiting for mines | −0.02 | 454 |

Without the wait for mines, 24 tournament games of 30 minutes alone had 87
deaths against 72, so the brain still waits for 20 mines.

The turns to dodge shells removed some tank hits during retreats, but more
pillbox hits came instead. The retreat at 5 armour is not clearly better
than at 10 in both tests, it dies more, and one more hit kills the tank. Earlier rejected changes: base
order with a look at the next base, a cover rule for pillbox approaches,
attacks on pillboxes that guard bases, the danger of enemy tanks in paths,
fighting on to 5 armour, other sizes of exploration chunks, and a stricter
rule for explored chunks.

The fight constants that `tune-fight.py` found in 60 generations
(`Simulator/Results/fight-tuning-2026-11-28`) keep a longer distance (4.5 to
7 tiles), brake above 0.76 tiles per second, lead the enemy by 0.34 of its
velocity, and do not dodge shells in a fight. They scored about 0.90 in the
arena against the old values. In full games against the old values, bases
held over the game, difference per game ± the standard error, and the deaths
of the tuned robot against the old one: tournament duels +0.00 ± 0.14 (636
against 729), open duels -0.15 ± 0.12 (739 against 957), four-player
tournament games +0.02 ± 0.16 (246 against 261). The tuned robot dies less,
but it does not hold more bases, so the old values stay.

## Open problems

- **Retreats.** A robot spends about 36% of a duel on the way to a base and
  on it, 13% of the duel to get shells with armour left.
- **Tank fights.** In duels between equal robots, most deaths come from
  the enemy tank during a retreat. A tank cannot see the armour of the
  enemy, so it cannot tell when to fight on. The fight settings make no
  clear difference in full games, also when they win most arena fights.
- **Open sea.** The brain ranks open sea low when it explores. An island
  far out of view takes minutes to find.
- **Builder.** The builder does not lay mines, build walls or build forts.
  No test damages a friendly pillbox yet, so its repairs are not tested. In
  256 duels each robot lost its builder in about 1 game of 10.
- **Sieges.** A sortie against a pillbox costs much armour. A block next to
  the pillbox helps, but an angry pillbox fires about twice as fast as a
  tank, so even two walls do not give a one-pass take of a full pillbox.
- **Pillbox work against a hunting tank.** A sortie leaves the tank with 10
  to 20 armour on its way to a base. An enemy tank that hunts kills it, so
  the pillbox that covers a friendly base waits for 2 minutes without an
  enemy tank. Against a robot that hunts all the time, that rarely
  happens, and the robots then take no more pillboxes than before. A sortie
  from a base that the pillbox covers would need no long way back.
- **A tank without bases.** In a tournament game such a tank spawns without
  shells (once the neutral bases are gone) and has nowhere to refuel, so a
  death does not help it. In an open game it now attacks pillboxes (see the
  entry on death as a refuel).
- **Visits to old places.** The visit to a place that the tank has not seen for
  5 minutes is not measured on its own: in the games of 30 minutes the brain
  rarely has nothing else to do. A real game against a person may show if
  the 5 minutes, the minimum distance of 12 tiles and the check of armour fit.
- **Tournament scenarios.** `boat-building` and `pill-open` have no forest,
  and `walled-base-closed` has no base to refuel on, so they cannot pass in
  a tournament game.
- **Older fields.** `tankdirection` and `Tank.direction` round down, and
  `Tank.friendly` is one-sided. Version 3 keeps them for version 2 robots.

## Next steps

[PLAN.md](PLAN.md) lists the next steps: first, learning from games
against people, forts, and the builders of both sides.
