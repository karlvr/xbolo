# XBolo Sim

`xbolo-sim` runs one XBolo game without a window and much faster than real
time. One robot plays alone on a map. The server, the client and the robot run
on one thread, one tick at a time, and talk through local socket pairs, so the
tool does not open network ports. A seed gives the same game every time.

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
| `%` | swamp | `P` | neutral pill |
| `o` | crater | `s` | start (at sea) |
| `:` | rubble | | |

The game makes every start tile deep sea and gives the tank a boat, so put each
start at sea next to the land, as real maps do.

`origin` places the top left character on the map (the default is 100, 100),
and `startDir` is the start direction, 0 to 15 (0 is east, 4 is north).
`expect` can give `captures`, `maxCaptureTick` and `maxDeaths`.

```bash
xbolo-sim --scenario Simulator/Scenarios/corridor-turns.json --out runs/corridor
```

With `--scenario`, the tool checks the expectations and prints one `RESULT`
line. `run-scenarios.py` runs all scenarios in parallel and prints a table:

```bash
Simulator/run-scenarios.py --save results.json
Simulator/run-scenarios.py --compare results.json
```

## Output

- `summary.json`: the bases at the end, the captures and their ticks, deaths,
  kills, distance, ticks alive, obstructed and stalled, the speed of the run and
  a hash of the trace. Two runs with the same seed give the same hash.
- `trace.jsonl`: one line per tick with the position, angle (`a`), heading
  (`h`), speed (`v`), turn rate (`w`), stocks, boat, obstruction, life and the
  keys of the robot (`A`ccelerate, `B`rake, `L`eft, `R`ight, gun `U`p and
  `D`own, `F`ire, `M`ine). When the robot gives debug information, each line
  also has its state (`s`) and goal tile (`tx`, `ty`).
- `events.jsonl`: the join, the state of each base and pill at the start and at
  each change, messages, deaths, spawns and each new path of the robot.
- `map.png`: the tiles that the player knows around the trail and the bases,
  with the trail (blue at the start, red at the end), deaths, captures and the
  last planned path.
- `frames/`: with `--frames`, pictures around the tank with the recent trail,
  the planned path (white) and the goal (yellow ring).
- `robot.log`: what the robot writes with `NSLog`.
