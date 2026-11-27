#!/usr/bin/env python3
"""Plays duels between two robots and prints the totals of each robot.

Each seed runs twice: once with robot A as the first player and B as the
opponent, and once the other way round. The second player of a duel tends to
hold more bases, so only a duel in both directions compares two robots
fairly. The totals are the deaths of each robot and the bases that each
holds at the end.

The tool deletes the trace of each duel after the duel, because 256 traces
take about 1.6 GB. Give --keep-traces to keep them.

The bases at the end of one duel vary much, so the tool also prints the
mean difference per game between A and B of the bases that each held over
the whole game, with its standard error.

Usage:
  Simulator/duel.py --a PATH [--b PATH] [--scenario FILE] [--seeds N] [--game-type TYPE]
"""
import argparse
import concurrent.futures
import json
import math
import os
import subprocess
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))


def build_sim():
    out = subprocess.run([os.path.join(HERE, "build.sh")], capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit(out.stdout + out.stderr)
    return out.stdout.strip().splitlines()[-1]


def held_difference(run_dir, ticks):
    """Returns the mean over the game of the bases of the first player minus
    those of the second, from the base events of a duel."""
    owners = {}
    last_tick = 0
    area = 0.0
    difference = 0
    with open(os.path.join(run_dir, "events.jsonl")) as f:
        for line in f:
            event = json.loads(line)
            if event["event"] != "base":
                continue
            area += difference * (event["tick"] - last_tick)
            last_tick = event["tick"]
            owners[event["base"]] = event["owner"]
            difference = sum(1 for o in owners.values() if o == "friendly") \
                - sum(1 for o in owners.values() if o == "hostile")
    area += difference * max(ticks - last_tick, 0)
    return area / ticks if ticks else 0.0


def mean_and_error(values):
    """Returns the mean of `values` and the standard error of the mean."""
    n = len(values)
    mean = sum(values) / n
    if n < 2:
        return mean, 0.0
    variance = sum((v - mean) ** 2 for v in values) / (n - 1)
    return mean, math.sqrt(variance / n)


def run_one(sim, first, second, scenario, seed, run_dir, game_type, keep_trace):
    """Plays one duel and returns (first deaths, first bases, second deaths,
    second bases, held difference of the first player)."""
    os.makedirs(run_dir, exist_ok=True)
    command = [sim, "--scenario", scenario, "--seed", str(seed), "--out", run_dir, "--opponents", "1"]
    if first:
        command += ["--robot", first]
    if second:
        command += ["--opponent-robot", second]
    if game_type:
        command += ["--game-type", game_type]
    subprocess.run(command, capture_output=True, text=True)
    if not keep_trace:
        trace = os.path.join(run_dir, "trace.jsonl")
        if os.path.exists(trace):
            os.remove(trace)
    with open(os.path.join(run_dir, "summary.json")) as f:
        summary = json.load(f)
    with open(os.path.join(run_dir, "opponent-1.json")) as f:
        opponent = json.load(f)
    held = held_difference(run_dir, summary["ticks"])
    return summary["deaths"], summary["bases"]["friendly"], opponent["deaths"], summary["bases"]["hostile"], held


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", help="the xbolo-sim tool (default: build it with build.sh)")
    p.add_argument("--a", help="the bundle of robot A (default: the Standard Autopilot next to the tool)")
    p.add_argument("--b", help="the bundle of robot B (default: the Standard Autopilot next to the tool)")
    p.add_argument("--scenario", default=os.path.join(HERE, "Scenarios", "everard-duel.json"),
                   help="the scenario to play (default: Scenarios/everard-duel.json)")
    p.add_argument("--seeds", type=int, default=32, help="the number of seeds (default 32)")
    p.add_argument("--first-seed", type=int, default=101, help="the first seed (default 101)")
    p.add_argument("--out", help="the folder for the runs (default: a new temporary folder)")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4, help="the number of runs at the same time")
    p.add_argument("--game-type", choices=["open", "tournament", "strict"],
                   help="the game type (default: the scenario's type)")
    p.add_argument("--keep-traces", action="store_true", help="keep the trace of each duel")
    args = p.parse_args()

    sim = args.sim or build_sim()
    out_dir = args.out or tempfile.mkdtemp(prefix="xbolo-duels-")
    seeds = range(args.first_seed, args.first_seed + args.seeds)
    jobs = [(seed, "ab") for seed in seeds] + [(seed, "ba") for seed in seeds]

    def play(job):
        seed, order = job
        first, second = (args.a, args.b) if order == "ab" else (args.b, args.a)
        return order, run_one(sim, first, second, args.scenario, seed, os.path.join(out_dir, f"{order}-{seed}"),
                              args.game_type, args.keep_traces)

    totals = {"A": [0, 0], "B": [0, 0]}
    end_differences = []
    held_differences = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for order, (d1, b1, d2, b2, held) in pool.map(play, jobs):
            a, b = ("A", "B") if order == "ab" else ("B", "A")
            totals[a][0] += d1
            totals[a][1] += b1
            totals[b][0] += d2
            totals[b][1] += b2
            sign = 1 if order == "ab" else -1
            end_differences.append(sign * (b1 - b2))
            held_differences.append(sign * held)

    print(f"{len(jobs)} duels. Runs in {out_dir}")
    for name in ("A", "B"):
        deaths, bases = totals[name]
        print(f"{name}: {deaths} deaths, {bases} bases held at the end")
    end_mean, end_error = mean_and_error(end_differences)
    held_mean, held_error = mean_and_error(held_differences)
    print(f"A minus B per game: {end_mean:+.2f} ± {end_error:.2f} bases at the end, "
          f"{held_mean:+.2f} ± {held_error:.2f} bases held over the game")


if __name__ == "__main__":
    main()
