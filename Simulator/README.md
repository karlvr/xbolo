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
| `--hidden-mines` | Hide the mines of other players. |
| `--vary-starts` | Move each start of the map by up to 3 sea or river tiles in each direction, by the seed. Without it, the opening of a game depends almost only on the start square, and Everard Island has only 16 starts. |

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
  `D`own, `F`ire, `M`ine), and the class of terrain under the tank (`tc`: 0
  fast, 1 grass, 2 forest, 3 slow) and the gun range in tiles (`gr`). When the robot gives debug information, each line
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
  (`pill`), or -1 when there is none. They show what likely fired. A
  `tile` event records each change of a tile, such as a wall that the
  builder builds or that shells damage, and a `pillshells` event each new
  shell of a pillbox in flight.
- `map.png`: the tiles that the player knows around the trail and the bases,
  with the trail (blue at the start, red at the end), deaths, captures and the
  last planned path.
- `frames/`: with `--frames`, pictures around the tank with the recent trail,
  the planned path (white) and the goal (yellow ring).
- `robot.log`: what the robot writes with `NSLog`.
- `opponent-N.log` and `opponent-N.json`: the log of opponent N, and its
  deaths, kills and the armour that it lost.
