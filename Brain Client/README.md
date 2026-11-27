# XBolo Brain

`xbolo-brain` joins an XBolo game over the network as a robot player. It
loads a robot bundle and steps the robot on each tick of the game, in real
time, as the app does for its own tank. The engine keeps one client in each
process, so each robot player is one process.

Use it to play against robots, or to put several robots in one game.

## From the app

In the Robots menu, choose **Add Robot Player** and a robot. The app starts
`xbolo-brain` from its own bundle, and the robot joins the game that the app
plays, with the address and password of that game. Each robot player shows
at the end of the Robots menu with a check mark. Choose it to take the
player out of the game. The robot players also leave when you close the
game or quit the app.

The app records the game of each robot player in its own folder:

```
~/Library/Application Support/XBolo/Robot Games/<date> <time> <player>/
```

## From the command line

```bash
xbolo-brain --host localhost --port 50000 --robot "Standard Autopilot.xbolorobot" --name "Autopilot 1" --out game-1
```

| Option | Meaning |
|---|---|
| `--host HOST` | The host of the game. |
| `--port PORT` | The TCP port of the game. |
| `--robot PATH` | The robot bundle (`.xbolorobot`). |
| `--name NAME` | The player name. The default is the robot's name. The game keeps 15 bytes. |
| `--password TEXT` | The password of the game. |
| `--out DIR` | Record the game to `DIR`. |
| `--trace-every N` | Write every Nth tick to the trace. The default is 10, five lines a second. |

The tool leaves the game when it gets `SIGINT`, `SIGTERM` or `SIGHUP`, when
its parent process ends, and when the game ends.

`Dedicated Host` serves a game without a window, so two robots can play each
other without the app:

```bash
"Dedicated Host" -t -p 40123 "Shared/Resources/Everard Island.bmap" &
xbolo-brain --host localhost --port 40123 --robot "Standard Autopilot.xbolorobot" --name "Brain A" &
xbolo-brain --host localhost --port 40123 --robot "Standard Autopilot.xbolorobot" --name "Brain B" &
```

## Recording

With `--out`, the tool writes these files:

- `events.jsonl`: one line for each event, with the tick since the join:
  - `players` when the players change
  - `base` and `pill` for each change of a base or a pillbox, with the
    owner as `friendly`, `hostile`, `neutral` or `carried` (by this
    player's tank), and its player
  - `hit` for each fall of the tank's armour, with the distances to the
    nearest enemy tank (`tank`) and to the nearest live pillbox that is not
    friendly (`pill`), or -1 when there is none
  - `death` and `spawn`, with the position and the stocks
  - `message` for each game message
- `trace.jsonl`: one line for each `--trace-every` ticks, with the position
  and stocks of the tank, the robot's state (`s`) and goal (`tx`, `ty`),
  and the positions of the other tanks (`tanks`).
- `summary.json`: the ticks, deaths, captures and the bases at the end.
- `robot.log`: what the robot writes with `NSLog`.

The recording keeps the true positions of all tanks, for analysis. The robot
gets only what a player sees.
