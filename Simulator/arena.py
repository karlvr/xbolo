#!/usr/bin/env python3
"""Plays many short fights between two robots in a small arena.

Each fight is a pair of games on the same map and the same starts, one with
robot A as the first player and one with robot B as the first player. Both
robots start with full stocks (an open game), on foot, a few tiles apart, at
random headings, in a walled square. A neutral base stands half way between
them, so that both robots drive towards each other. Each game ends
at the first death or at the time limit. The tool prints the wins of robot A
with the standard error, and the damage, the shells and the time of the
fights.

The arena has three layouts: `grass` (open grass), `cover` (forest and walls)
and `road` (a cross of road over grass). A fight gives the same layout and
the same positions to the same seed, so two runs of the tool with the same
arguments play the same fights.

A robot that was built with the compilation condition FIGHT_TUNING reads the
values of its fight controller from a JSON file. `--a-params` and
`--b-params` give that file for A and for B. Such a robot fights with a
learned network instead when `--a-net` or `--b-net` gives the JSON file of
the network (see NeuralFightController.swift).

Usage:
  Simulator/arena.py --sim SIM --a PATH [--b PATH] [--fights N] [--first-seed N]
                     [--layout all|grass|cover|road] [--out DIR] [--report]
"""
import argparse
import collections
import concurrent.futures
import json
import math
import os
import random
import shutil
import subprocess
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))

LAYOUTS = ("grass", "cover", "road")
SIZE = 32          # the tiles on each side of the arena, with the wall
ORIGIN = (99, 99)
# The distance in tiles between the two robots at the start, by default. A robot
# starts a fight within 6.5 tiles, so the fights start at once.
MIN_DISTANCE, MAX_DISTANCE = 4.0, 6.4


def build_sim():
    out = subprocess.run([os.path.join(HERE, "build.sh")], capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit(out.stdout + out.stderr)
    return out.stdout.strip().splitlines()[-1]


# MARK: - Maps

def connected(rows, a, b):
    """Returns true when a tank can drive from tile a to tile b without a wall."""
    seen = {a}
    todo = [a]
    while todo:
        x, y = todo.pop()
        if (x, y) == b:
            return True
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (x + dx, y + dy)
            if n not in seen and rows[n[1]][n[0]] != "#":
                seen.add(n)
                todo.append(n)
    return False


def make_fight(seed, layout, min_distance=MIN_DISTANCE, max_distance=MAX_DISTANCE, magnet=False):
    """Returns the scenario fields of the fight with this seed: the map, the
    directions of the two starts, the spawn tiles of the two robots and the
    tile of the base, or None without a `magnet`."""
    rng = random.Random(seed * 1000003 + LAYOUTS.index(layout))
    while True:
        centre = (rng.uniform(11, SIZE - 11), rng.uniform(11, SIZE - 11))
        angle = rng.uniform(0, 2 * math.pi)
        half = rng.uniform(min_distance, max_distance) / 2
        first = (round(centre[0] + math.cos(angle) * half), round(centre[1] + math.sin(angle) * half))
        second = (round(centre[0] - math.cos(angle) * half), round(centre[1] - math.sin(angle) * half))
        distance = math.hypot(first[0] - second[0], first[1] - second[1])
        if min_distance <= distance <= max_distance and all(3 <= c <= SIZE - 4 for c in first + second):
            break
    base = ((first[0] + second[0]) // 2, (first[1] + second[1]) // 2)
    rows = [["#" if x in (0, SIZE - 1) or y in (0, SIZE - 1) else "." for x in range(SIZE)] for y in range(SIZE)]
    keep_clear = {first, second, base} if magnet else {first, second}
    near = lambda tile, r: any(abs(tile[0] - k[0]) <= r and abs(tile[1] - k[1]) <= r for k in keep_clear)
    if layout == "cover":
        for _ in range(60):
            x, y = rng.randrange(2, SIZE - 2), rng.randrange(2, SIZE - 2)
            if near((x, y), 2):
                continue
            # Forest comes in lines one tile wide, so that no tank hides in deep
            # forest (a tank in the middle of a forest block is hidden from
            # tanks that are more than 3 tiles away). Walls come in lines too.
            tile = rng.choice("TTTW")
            length = rng.randint(1, 4) if tile == "W" else rng.randint(1, 3)
            horizontal = rng.random() < 0.5
            for i in range(length):
                tx, ty = (x + i, y) if horizontal else (x, y + i)
                if tx < SIZE - 1 and ty < SIZE - 1 and not near((tx, ty), 2):
                    rows[ty][tx] = "#" if tile == "W" else "T"
    elif layout == "road":
        # A cross of road over the middle of the two robots.
        for i in range(1, SIZE - 1):
            for tile in ((i, base[1]), (base[0], i)):
                rows[tile[1]][tile[0]] = "="
    if magnet:
        rows[base[1]][base[0]] = "B"
    if not connected(rows, first, second) or (magnet and not (connected(rows, first, base) and connected(rows, second, base))):
        return make_fight(seed + 7919, layout, min_distance, max_distance, magnet)
    # The map needs a start for each robot. The starts lie in the sea beyond
    # the wall, and the robots spawn on foot at their own tiles (`spawns`).
    # The starts come in reading order, so the first spawn is for the first
    # start.
    rows = [["-"] + r + ["-"] for r in rows]
    rows = [["-"] * (SIZE + 2)] + rows + [["-"] * (SIZE + 2)]
    rows[0][1] = "s"
    rows[0][3] = "s"
    spawns = [(first[0] + 1, first[1] + 1), (second[0] + 1, second[1] + 1)]
    return {"map": ["".join(r) for r in rows], "spawns": spawns,
            "startDirs": [rng.randrange(16), rng.randrange(16)]}


def write_scenario(path, fight, ticks):
    scenario = {
        "description": "A fight to the death in the arena.",
        "map": fight["map"], "origin": list(ORIGIN), "startDirs": fight["startDirs"],
        "spawns": [list(s) for s in fight["spawns"]],
        "ticks": ticks, "opponents": 1, "gameType": "open", "fixedStarts": True, "endOnDeath": True,
    }
    with open(path, "w") as f:
        json.dump(scenario, f)


# MARK: - Games

class Game:
    """The result of one game, from the side of the first player and the
    second player. `winner` is "first", "second", "draw", "timeout" or "crash"
    (the simulator stopped on an assertion of the engine, and the game counts
    as a draw)."""

    def __init__(self, summary, opponent, ticks_limit):
        if summary is None or opponent is None:
            self.winner = "crash"
            self.ticks = 0
            self.first = {"armourLost": 0, "taken": 0, "shells": 0}
            self.second = {"armourLost": 0, "taken": 0, "shells": 0}
            return
        dead = summary["deadPlayers"]
        first, second = summary["player"], opponent["player"]
        if first in dead and second in dead:
            self.winner = "draw"
        elif first in dead:
            self.winner = "second"
        elif second in dead:
            self.winner = "first"
        else:
            self.winner = "timeout"
        self.ticks = summary["ticks"]
        # `taken` counts the hits on the tank, with the hit that killed it, and
        # `shells` the shells that it fired.
        self.first = {"armourLost": summary["armourLost"], "taken": summary["hits"] + (first in dead),
                      "shells": summary["shellsFired"]}
        self.second = {"armourLost": opponent["armourLost"], "taken": opponent["hits"] + (second in dead),
                       "shells": opponent["shellsFired"]}


def play_game(sim, main, other, fight, seed, run_dir, ticks, main_params, other_params, keep_trace,
              main_net=None, other_net=None):
    """Plays one game with robot `main` as the first player and returns a Game.
    `main_params` and `other_params` are the fight parameters (JSON files) of
    the two robots, and `main_net` and `other_net` their fight networks, for
    robots built for tuning."""
    os.makedirs(run_dir, exist_ok=True)
    scenario = os.path.join(run_dir, "scenario.json")
    write_scenario(scenario, fight, ticks)
    command = [sim, "--scenario", scenario, "--seed", str(seed), "--out", run_dir]
    if main:
        command += ["--robot", main]
    if other:
        command += ["--opponent-robot", other]
    env = dict(os.environ)
    for name, main_value, other_value in (("FIGHTPARAMS", main_params, other_params), ("FIGHTNET", main_net, other_net)):
        env.pop("XB" + name, None)
        if main_value:
            env["XB" + name] = main_value
        env["XBOPPONENT" + name] = other_value or ""
    subprocess.run(command, capture_output=True, text=True, env=env)
    try:
        with open(os.path.join(run_dir, "summary.json")) as f:
            summary = json.load(f)
        with open(os.path.join(run_dir, "opponent-1.json")) as f:
            opponent = json.load(f)
    except FileNotFoundError:
        summary = opponent = None
    game = Game(summary, opponent, ticks)
    if not keep_trace:
        for name in ("trace.jsonl", "events.jsonl", "robot.log", "opponent-1.log", "map.png"):
            try:
                os.remove(os.path.join(run_dir, name))
            except FileNotFoundError:
                pass
    return game


def play_fights(sim, a, b, fights, first_seed, layouts, out_dir, ticks, a_params=None, b_params=None,
                keep_traces=False, jobs=None, distances=(MIN_DISTANCE, MAX_DISTANCE), magnet=False,
                a_net=None, b_net=None):
    """Plays `fights` fights, two games each, and returns a list of
    (layout, game with A first, game with B first)."""
    plan = [(first_seed + i, layouts[i % len(layouts)]) for i in range(fights)]

    def play(item):
        seed, layout = item
        fight = make_fight(seed, layout, distances[0], distances[1], magnet)
        base = os.path.join(out_dir, f"{layout}-{seed}")
        ab = play_game(sim, a, b, fight, seed, base + "-ab", ticks, a_params, b_params, keep_traces, a_net, b_net)
        ba = play_game(sim, b, a, fight, seed, base + "-ba", ticks, b_params, a_params, keep_traces, b_net, a_net)
        return layout, ab, ba

    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs or os.cpu_count() or 4) as pool:
        return list(pool.map(play, plan))


# MARK: - Statistics

def mean_and_error(values):
    """Returns the mean of `values` and the standard error of the mean."""
    n = len(values)
    mean = sum(values) / n
    if n < 2:
        return mean, 0.0
    variance = sum((v - mean) ** 2 for v in values) / (n - 1)
    return mean, math.sqrt(variance / n)


def scores(results):
    """Returns the score of robot A on each fight: the mean of its two games,
    each 1 for a win, 0.5 for a draw or a timeout, 0 for a loss. The two games
    of a fight share the map and the starts, so the standard error counts
    fights, not games."""
    values = []
    for _, ab, ba in results:
        pair = []
        for game, a_is_first in ((ab, True), (ba, False)):
            if game.winner in ("draw", "timeout", "crash"):
                pair.append(0.5)
            else:
                pair.append(1.0 if (game.winner == "first") == a_is_first else 0.0)
        values.append(sum(pair) / 2)
    return values


# The weight of the balance of hits against the score in a fitness.
DAMAGE_WEIGHT = 0.02


def fitness(results):
    """Returns the mean score of robot A over `results` (see `scores`) and the
    mean balance of its hits per fight: the hits that it landed minus the hits
    that it took, over both games, in units of 16 hits. A search adds the
    balance with the weight DAMAGE_WEIGHT, so that fights without a winner
    still count."""
    values = scores(results)
    balance = []
    for _, ab, ba in results:
        landed = ab.second["taken"] + ba.first["taken"]
        taken = ab.first["taken"] + ba.second["taken"]
        balance.append((landed - taken) / 16.0)
    return sum(values) / len(values), sum(balance) / len(balance)


def a_side(game, a_is_first):
    return (game.first, game.second) if a_is_first else (game.second, game.first)


def summarize(results, title=""):
    """Returns the lines of the report for `results`."""
    games = [(ab, True) for _, ab, _ in results] + [(ba, False) for _, _, ba in results]
    values = scores(results)
    mean, error = mean_and_error(values)
    decided = [(g, a_first) for g, a_first in games if g.winner in ("first", "second")]
    wins = sum(1 for g, a_first in decided if (g.winner == "first") == a_first)
    losses = len(decided) - wins
    draws = sum(1 for g, _ in games if g.winner == "draw")
    timeouts = sum(1 for g, _ in games if g.winner == "timeout")
    crashes = sum(1 for g, _ in games if g.winner == "crash")
    lines = [f"{title}{len(games)} games: A wins {wins}, B wins {losses}, draws {draws}, timeouts {timeouts}"
             + (f", crashes {crashes}" if crashes else ""),
             f"  score of A {mean:.3f} ± {error:.3f} (standard error over {len(values)} fights)"]
    mine = collections.defaultdict(list)
    for game, a_is_first in games:
        a, b = a_side(game, a_is_first)
        mine["ticks"].append(game.ticks)
        mine["shellsA"].append(a["shells"])
        mine["shellsB"].append(b["shells"])
        mine["hitsA"].append(b["taken"])
        mine["hitsB"].append(a["taken"])
    total = lambda key: sum(mine[key])
    lines.append(f"  mean fight time {sum(mine['ticks']) / len(games) / 50:.1f} s; "
                 f"shells A {total('shellsA') / len(games):.1f}, B {total('shellsB') / len(games):.1f}; "
                 f"hits landed by A {total('hitsA') / len(games):.2f}, by B {total('hitsB') / len(games):.2f}; "
                 f"hit rate A {total('hitsA') / max(1, total('shellsA')):.2f}, B {total('hitsB') / max(1, total('shellsB')):.2f}")
    return lines


def fight_report(out_dir):
    """Returns the lines of a report on how the first robot fights in the
    games of `out_dir`, from their traces. Run the arena with --keep-traces."""
    stats = collections.defaultdict(float)
    ends = collections.Counter()
    fight_lengths, first_fire, distances, margin = [], [], [], []
    for name in sorted(os.listdir(out_dir)):
        run = os.path.join(out_dir, name)
        try:
            with open(os.path.join(run, "summary.json")) as f:
                summary = json.load(f)
            with open(os.path.join(run, "opponent-1.json")) as f:
                opponent = json.load(f)
            trace = [json.loads(line) for line in open(os.path.join(run, "trace.jsonl"))]
            events = [json.loads(line) for line in open(os.path.join(run, "events.jsonl"))]
        except (FileNotFoundError, NotADirectoryError):
            continue
        game = Game(summary, opponent, 0)
        by_tick = {row["t"]: row for row in trace}
        fight_ticks = [row for row in trace if row["s"] == "fightingTank"]
        if not fight_ticks:
            ends["no fight"] += 1
            continue
        start = fight_ticks[0]["t"]
        stats["games"] += 1
        stats["fightTicks"] += len(fight_ticks)
        fight_lengths.append(trace[-1]["t"] - start)
        fired = [row["t"] for row in trace if "F" in row["keys"]]
        if fired:
            first_fire.append(fired[0] - start)
        stats["shells"] += summary["shellsFired"]
        stats["landed"] += opponent["hits"]
        stats["taken"] += summary["hits"]
        turning = [row for row in fight_ticks if abs(row["w"]) > 0.1]
        stats["turningTicks"] += len(turning)
        stats["fightingSpeed"] += sum(abs(row["v"]) for row in fight_ticks)
        for row in fight_ticks:
            if "ex" in row:
                distances.append(math.hypot(row["ex"] - row["x"], row["ey"] - row["y"]))
        for event in events:
            if event["event"] != "hit":
                continue
            row = by_tick.get(event["tick"])
            if not row:
                continue
            stats["hitsOnUs"] += 1
            # A shell takes up to 0.9 s to fly, so look at the turn when the hit lands
            # and at the turn in the second before it.
            window = [by_tick[t] for t in range(event["tick"] - 10, event["tick"] + 1) if t in by_tick]
            stats["hitsWhileTurning"] += abs(row["w"]) > 0.1
            stats["hitsAfterTurning"] += any(abs(r["w"]) > 0.1 for r in window)
            stats["hitsMoving"] += abs(row["v"]) > 0.5
        ends[game.winner if game.winner in ("draw", "timeout") else "kill"] += 1
        if game.winner in ("first", "second"):
            winner = game.first if game.winner == "first" else game.second
            loser = game.second if game.winner == "first" else game.first
            margin.append((40 - winner["armourLost"]) // 5)
    n = max(1, stats["games"])
    lines = [f"{int(stats['games'])} games with a fight; the first robot's view:",
             f"  fight time {sum(fight_lengths) / n / 50:.1f} s from the first tick in the fight state to the end of the game; "
             f"first shot {sum(first_fire) / max(1, len(first_fire)) / 50:.2f} s after the fight starts",
             f"  shells fired {stats['shells'] / n:.1f}, hits landed {stats['landed'] / n:.2f} (hit rate {stats['landed'] / max(1, stats['shells']):.2f}), "
             f"hits taken {stats['taken'] / n:.2f}",
             f"  mean distance to the enemy {sum(distances) / max(1, len(distances)):.2f} tiles, "
             f"mean speed in the fight {stats['fightingSpeed'] / max(1, stats['fightTicks']):.2f} tiles/s",
             f"  turning (|turn rate| > 0.1 rad/s) {stats['turningTicks'] / max(1, stats['fightTicks']):.2f} of the fight ticks; "
             f"{stats['hitsWhileTurning'] / max(1, stats['hitsOnUs']):.2f} of the hits on it land while it turns, "
             f"{stats['hitsAfterTurning'] / max(1, stats['hitsOnUs']):.2f} within 0.2 s after a turn; "
             f"{stats['hitsMoving'] / max(1, stats['hitsOnUs']):.2f} land while it moves faster than 0.5 tiles/s",
             f"  endings: {dict(ends)}",
             f"  winner armour left, in hits of 5 armour: mean {sum(margin) / max(1, len(margin)):.2f}"]
    return lines


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", help="the xbolo-sim tool (default: build it with build.sh)")
    p.add_argument("--a", help="the bundle of robot A (default: the Standard Autopilot next to the tool)")
    p.add_argument("--b", help="the bundle of robot B (default: the Standard Autopilot next to the tool)")
    p.add_argument("--a-params", help="the fight parameters (JSON) of A, for a robot built for tuning")
    p.add_argument("--b-params", help="the fight parameters (JSON) of B, for a robot built for tuning")
    p.add_argument("--a-net", help="the fight network (JSON) of A, for a robot built for tuning")
    p.add_argument("--b-net", help="the fight network (JSON) of B, for a robot built for tuning")
    p.add_argument("--fights", type=int, default=64, help="the number of fights, two games each (default 64)")
    p.add_argument("--first-seed", type=int, default=1, help="the seed of the first fight (default 1)")
    p.add_argument("--layout", default="all", choices=("all",) + LAYOUTS, help="the layout (default: all three in turn)")
    p.add_argument("--min-distance", type=float, default=MIN_DISTANCE, help="the least distance between the robots at the start, in tiles")
    p.add_argument("--max-distance", type=float, default=MAX_DISTANCE, help="the greatest distance between the robots at the start, in tiles")
    p.add_argument("--magnet", action="store_true",
                   help="put a neutral base between the robots, so that they drive towards each other (use it with "
                        "--max-distance above 6.5; a robot that sits on the base cannot be shot)")
    p.add_argument("--ticks", type=int, default=2500, help="the time limit of a game in ticks (default 2500)")
    p.add_argument("--out", help="the folder for the runs (default: a new temporary folder, deleted at the end)")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4, help="the number of games at the same time")
    p.add_argument("--keep-traces", action="store_true", help="keep the trace and the log of each game")
    p.add_argument("--report", action="store_true",
                   help="print how the first robot of each game fights, from the traces (implies --keep-traces)")
    args = p.parse_args()

    args.keep_traces = args.keep_traces or args.report
    sim = args.sim or build_sim()
    layouts = LAYOUTS if args.layout == "all" else (args.layout,)
    temporary = args.out is None
    out_dir = args.out or tempfile.mkdtemp(prefix="xbolo-arena-")
    try:
        results = play_fights(sim, args.a, args.b, args.fights, args.first_seed, layouts, out_dir, args.ticks,
                              args.a_params, args.b_params, args.keep_traces, args.jobs,
                              (args.min_distance, args.max_distance), args.magnet, args.a_net, args.b_net)
        for line in summarize(results):
            print(line)
        if len(layouts) > 1:
            for layout in layouts:
                for line in summarize([r for r in results if r[0] == layout], f"{layout}: "):
                    print(line)
        if args.report:
            for line in fight_report(out_dir):
                print(line)
    finally:
        if temporary and not args.keep_traces:
            shutil.rmtree(out_dir, ignore_errors=True)
    if args.keep_traces:
        print(f"Runs in {out_dir}")


if __name__ == "__main__":
    main()
