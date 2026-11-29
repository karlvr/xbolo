# XBolo Sim

`xbolo-sim` runs one XBolo game without a window and much faster than real
time. One robot plays on a map, alone or against opponent robots. The server,
the client and the robot run on one thread, one tick at a time, and talk
through local socket pairs, so the tool does not open network ports. A seed
gives the same game every time.

The engine keeps the client in a global structure, so each opponent runs in
its own `xbolo-sim` process. On each tick the first process tells each
opponent to take its step, in order, and relays the tank updates between the
clients, because the server does not relay them in local mode.

## Build

```bash
Simulator/build.sh
```

The script generates the Xcode project, builds `xbolo-sim` and the Standard
Autopilot robot in the Release configuration, and prints the path of the tool.

## Run

```bash
xbolo-sim --map "Shared/Resources/Everard Island.bmap" --seed 1 --ticks 30000 --out runs/everard-1
```

| Option | Meaning |
|---|---|
| `--map FILE` | The map to play (`.bmap`). |
| `--robot PATH` | The robot bundle. The default is `Standard Autopilot.xbolorobot` next to the tool. |
| `--seed N` | The random seed. The default is 1. |
| `--ticks N` | The number of game ticks, 50 per second. The default is 30000 (10 minutes). |
| `--out DIR` | The folder for the output files. Without it, the tool prints only the summary. |
| `--trace-every N` | Write every Nth tick to the trace. The default is 1. |
| `--frames N` | Write a picture of the 40 × 40 tiles around the tank every N ticks to `frames/`. |
| `--name NAME` | The player name. The default is Robot. |
| `--dump-tiles X,Y,R` | At the end, print the tiles that the player saw within R tiles of (X, Y), in the characters of text maps. |
| `--opponents N` | Play against N opponent robots. The default is the scenario's `opponents`, or 0. The map needs a start for each robot. |
| `--opponent-robot PATH` | The opponents' robot bundle. The default is the first robot's bundle. |
| `--game-type TYPE` | `open`, `tournament` or `strict`. The default is the scenario's `gameType`, or `open`. |

The simulator hosts a domination game with a base control time of about 11
days, so the game does not end when the robot owns every base. When a
domination game ends, the server stops cooling pillboxes and refilling
bases.

The game type sets the stocks of a tank at each spawn:

| Game type | Armour | Shells | Mines | Trees |
|---|---|---|---|---|
| `open` | 40 | 40 | 40 | 40 |
| `tournament` | 40 | 2 for each neutral base | 0 | 0 |
| `strict` | 40 | 0 | 0 | 0 |

Most people play tournament games.

## Scenarios

A scenario is a JSON file in `Scenarios/` with a map, a number of ticks, the
seeds to run and the results to expect. The map is either a `.bmap` file
(`mapFile`) or a small text map (`map`), with one character per tile:

| Character | Tile | Character | Tile |
|---|---|---|---|
| `#` | wall | `-` or space | sea |
| `=` | road | `b` | boat |
| `.` | grass | `m` | mined grass |
| `T` | forest | `B` | neutral base |
| `~` | river | `H` | hostile base |
| `W` | hostile base with 3 armour | | |
| `%` | swamp | `P` | neutral pill |
| `o` | crater | `s` | start (at sea) |
| `:` | rubble | | |

The game makes every start tile deep sea and gives the tank a boat, so put each
start at sea next to the land, as real maps do.

`gameType` gives the game type: `open` (the default), `tournament` or
`strict`. `origin` places the top left character on the map (the default is 100, 100),
and `startDir` is the start direction, 0 to 15 (0 is east, 4 is north).
`startDirs` gives a direction for each start, in the order of the starts on the
map (the top row first, then from left to right).

Four more keys make a fight to the death, as `arena.py` uses them:

| Key | Meaning |
|---|---|
| `fixedStarts` | Each player spawns at the start with its own number, in the order of the starts on the map, and not at a random start. The robot is player 0, and opponent N is player N. |
| `spawns` | A list of (column, row) tiles of the text map, one for each player. A player with a spawn tile starts there on foot, without a boat, and not on its start. The map still needs a start for each player, and the starts can lie outside the playing area. |
| `endOnDeath` | The run ends on the tick at which a tank dies. `summary.json` gives the dead players in `deadPlayers`, and the trace also gives the position, the angle and the speed of the nearest other tank. |
`expect` can give:

| Key | The run passes when |
|---|---|
| `captures` | the robot captures at least this number of bases. |
| `maxCaptureTick` | the capture that `captures` asks for comes no later than this tick. |
| `pillCaptures` | the robot captures at least this number of pillboxes. |
| `placedPills` | at least this number of friendly pillboxes stand on the map at the end. |
| `maxDeaths` | the robot dies no more than this number of times. |

The scenarios test one skill each, except for these:

- `everard-island`: 10 minutes on Everard Island with 8 seeds, a test of
  base capture on a real map.
- `everard-pills`: 30 minutes on Everard Island with 4 seeds, a test of
  pillbox attacks.
- `everard-tournament`: 10 minutes on Everard Island alone in a tournament
  game, with 8 seeds.
- `everard-duel`: 10 minutes on Everard Island against one opponent in a
  tournament game, with 4 seeds. Give `run-scenarios.py --opponent-robot`
  an earlier robot to compare two robots.
- `Islands/`: 12 random islands from `generate-islands.py`, a test on maps
  that the robot was not tuned for. Run them with `--dir Simulator/Islands`.

```bash
xbolo-sim --scenario Simulator/Scenarios/corridor-turns.json --out runs/corridor
```

With `--scenario`, the tool checks the expectations and prints one `RESULT`
line. `run-scenarios.py` runs all scenarios in parallel and prints a table:

```bash
Simulator/run-scenarios.py --save results.json
Simulator/run-scenarios.py --compare results.json
```

`--game-type` plays every scenario in one game type. Some scenarios cannot
pass in a tournament game: for example, `walled-base-closed` gives the tank
only 2 shells and no base to refuel on.

## Benchmark

`benchmark.py` runs a fixed set of tests and prints one page of results:

- Everard Island alone, 24 seeds, in tournament and open games of 60
  minutes: the time to hold all bases, the time to hold all bases and all
  pillboxes, the pillboxes held at 30 and at 60 minutes, and the deaths.
- The pillbox takes in `Takes/`: one or two neutral pillboxes on open grass,
  near forest and beside a river, and the time of each capture.
- The scenarios and the islands: the runs that pass.
- Training Barrage in `Maps/`, alone, 4 seeds, in open games of 30
  minutes: the neutral pillboxes held at 10, 20 and 30 minutes, and the
  deaths. The 4 pillboxes of the first player do not count.
- With `--opponent PATH`, tournament duels of 10 and 30 minutes and
  four-player games against each opponent. This part takes about 25
  minutes for each opponent.

```bash
Simulator/benchmark.py
Simulator/benchmark.py --opponent "path/to/old.xbolorobot"
```

The first four parts take about 2 minutes. The tool saves the results to
`Results/benchmark-<date>-<commit>.json`.

`Maps/` holds maps from outside this project. `Maps/README.md` gives the
source and the license of each map.

## Duels

`duel.py` plays a duel scenario between two robots in both directions and
prints the deaths of each robot and the bases that each holds at the end.
It also prints the mean difference per game between robot A and robot B of
the bases at the end and of the bases held over the whole game, each with
its standard error:

```bash
Simulator/duel.py --a "path/to/new.xbolorobot" --b "path/to/old.xbolorobot" --seeds 128
```

The second player of a duel tends to hold more bases, so compare robots only
in both directions. The bases at the end of one duel vary much: in 64 duels
the standard error of the difference is about 0.67 bases per game. The
bases held over the game vary less: in 256 duels, 128 seeds in each
direction, the standard error is about 0.18. A change can help against one
robot and hurt against another, so try a change against more than one
earlier robot. `--first-seed` gives other seeds for a second test.

`ffa.py` plays four-player games. On each seed it plays one game with
robot A and one with robot B as the first player, each time against three B
robots, and prints the mean difference of the first player's bases held,
with its standard error:

```bash
Simulator/ffa.py --a "path/to/new.xbolorobot" --b "path/to/old.xbolorobot" --seeds 64
```

The duels are tournament games, from the scenario. `--game-type` plays
another game type. The tool deletes the trace of each duel, because 256
traces take about 1.6 GB. `--keep-traces` keeps them.

## Arena

`arena.py` plays many short fights between two robots and prints the wins of
robot A with the standard error. A fight is a pair of games on the same map and
the same starts, one with A as the first player and one with B as the first
player. In each game, the two robots spawn on foot in a walled square of 30 by
30 tiles, 4 to 6.4 tiles apart (a robot starts a fight within 6.5 tiles), at
random headings, with full stocks (an open game). The game ends at the first
death, or after 2500 ticks (50 seconds). The three layouts are `grass` (open
grass), `cover` (lines of forest and walls) and `road` (a cross of road over
grass). A seed gives the same layout, positions and headings.

```bash
Simulator/arena.py --sim path/to/xbolo-sim --a "path/to/new.xbolorobot" --b "path/to/old.xbolorobot" --fights 300
```

The score of A is 1 for a win, 0.5 for a draw (both tanks die on the same tick)
or a timeout, and 0 for a loss, averaged over the two games of a fight. The
standard error counts fights. The tool also prints the shells, the hits and the
time of the fights. `--report` keeps the traces and prints how the first robot
of each game fights: the time to the first shot, the distance, the speed, and
how many of the hits on it land while it turns. `--min-distance`,
`--max-distance` and `--magnet` change the distance of the start. With
`--magnet` a neutral base stands between the robots, so they drive towards
each other from farther away. A robot that sits on the base cannot be shot,
so such fights often end without a fight.

Two copies of the same robot give exactly 0.5 with 0 error: the game is
deterministic and the two games of a fight are mirror images.

A robot that was built with `Simulator/build-tuning.sh` (the compilation
condition `FIGHT_TUNING`) reads the constants of its fight controller from the
JSON file that the variable `XBFIGHTPARAMS` names. `arena.py --a-params` and
`--b-params` set it for A and for B (the simulator gives the opponent the
file that `XBOPPONENTFIGHTPARAMS` names). `tune-fight.py` searches for the
constants with a separable CMA-ES: each candidate plays 240 fights against a
fixed robot, and a new generation plays new fights.

```bash
Simulator/build-tuning.sh /tmp/xbolo-tuning
Simulator/tune-fight.py --sim /tmp/xbolo-tuning/Build/Products/Release/xbolo-sim \
    --robot "/tmp/xbolo-tuning/Build/Products/Release/Standard Autopilot.xbolorobot" \
    --opponent "path/to/old.xbolorobot" --out /tmp/tune
```

A tuning robot fights with a learned network instead when the variable
`XBFIGHTNET` names the JSON file of the network (`XBOPPONENTFIGHTNET` for the
opponent, and `arena.py --a-net` and `--b-net`). The network adds its outputs
to the choice of the classical controller, so a network whose output layer is
all 0 fights exactly like the classical controller. `train-fighter.py` trains
the network with an evolution strategy: each generation plays mirrored pairs
of random changes to the network in arena fights against a pool of opponents,
and steps towards the better changes. Give several opponents. A network that
always brakes wins every fight against the tuned classical controller, so one
opponent teaches one trick.

```bash
R="/tmp/xbolo-tuning/Build/Products/Release/Standard Autopilot.xbolorobot"
Simulator/train-fighter.py --sim /tmp/xbolo-tuning/Build/Products/Release/xbolo-sim --robot "$R" \
    --params tuned.json --opponent "$R" --opponent "$R::tuned.json" \
    --opponent "$R::tuned.json::brake.json" --out /tmp/train
```

## Output

- `summary.json`: the bases and pillboxes at the end, the captures of each
  and their ticks, deaths, kills, distance, ticks alive, obstructed and
  stalled, the game type, the speed of the run and a hash of the trace. Two
  runs with the same seed give the same hash. `movingTicks` gives the ticks
  in which the tank moved on each class of terrain: `fast` (road, base, or
  water in a boat), `grass`, `forest` and `slow` (river, swamp, crater and
  rubble). `slowTiles` gives the 20 tiles of forest or slow terrain with the
  most ticks of movement, where roads save the most time.
- `trace.jsonl`: one line per tick with the position, angle (`a`), heading
  (`h`), speed (`v`), turn rate (`w`), stocks, boat, obstruction, life and the
  keys of the robot (`A`ccelerate, `B`rake, `L`eft, `R`ight, gun `U`p and
  `D`own, `F`ire, `M`ine). When the robot gives debug information, each line
  also has its state (`s`) and goal tile (`tx`, `ty`). While the builder is
  out of the tank, each line also has its status (`bs`: 1 goes to its tile,
  2 works, 3 waits, 4 walks back, 5 parachutes) and its position (`bx`,
  `by`).
- `events.jsonl`: the join, the state of each base and pill at the start and at
  each change, messages, deaths, spawns and each new path of the robot. A
  `pillstate` event records each change of a pillbox's armour and fire
  interval. A player does not see the interval, so it is there only to test
  a robot's estimates. A `hit` event records each fall of the tank's
  armour, with the armour lost and the distances to the nearest enemy tank
  (`tank`) and to the nearest live pillbox that is not the player's
  (`pill`), or -1 when there is none. They show what likely fired.
- `map.png`: the tiles that the player knows around the trail and the bases,
  with the trail (blue at the start, red at the end), deaths, captures and the
  last planned path.
- `frames/`: with `--frames`, pictures around the tank with the recent trail,
  the planned path (white) and the goal (yellow ring).
- `robot.log`: what the robot writes with `NSLog`.
- `opponent-N.log` and `opponent-N.json`: the log of opponent N, and its
  deaths, kills and the armour that it lost. The engine does not count
  kills, so they are 0.

## Results

`Results/` keeps the saved results of the robot after each main change, for
`--compare`. The files that start with `islands-` are for `Islands/`.
