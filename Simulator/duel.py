#!/usr/bin/env python3
"""Plays duels between two robots and prints the totals of each robot.

Each seed runs twice: once with robot A as the first player and B as the
opponent, and once the other way round. The second player of a duel tends to
hold more bases, so only a duel in both directions compares two robots
fairly. The totals are the deaths of each robot and the bases that each
holds at the end.

Usage:
  Simulator/duel.py --a PATH [--b PATH] [--scenario FILE] [--seeds N]
"""
import argparse
import concurrent.futures
import json
import os
import subprocess
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))


def build_sim():
    out = subprocess.run([os.path.join(HERE, "build.sh")], capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit(out.stdout + out.stderr)
    return out.stdout.strip().splitlines()[-1]


def run_one(sim, first, second, scenario, seed, run_dir):
    """Plays one duel and returns (first deaths, first bases, second deaths, second bases)."""
    os.makedirs(run_dir, exist_ok=True)
    command = [sim, "--scenario", scenario, "--seed", str(seed), "--out", run_dir, "--opponents", "1"]
    if first:
        command += ["--robot", first]
    if second:
        command += ["--opponent-robot", second]
    subprocess.run(command, capture_output=True, text=True)
    with open(os.path.join(run_dir, "summary.json")) as f:
        summary = json.load(f)
    with open(os.path.join(run_dir, "opponent-1.json")) as f:
        opponent = json.load(f)
    return summary["deaths"], summary["bases"]["friendly"], opponent["deaths"], summary["bases"]["hostile"]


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
    args = p.parse_args()

    sim = args.sim or build_sim()
    out_dir = args.out or tempfile.mkdtemp(prefix="xbolo-duels-")
    seeds = range(args.first_seed, args.first_seed + args.seeds)
    jobs = [(seed, "ab") for seed in seeds] + [(seed, "ba") for seed in seeds]

    def play(job):
        seed, order = job
        first, second = (args.a, args.b) if order == "ab" else (args.b, args.a)
        return order, run_one(sim, first, second, args.scenario, seed, os.path.join(out_dir, f"{order}-{seed}"))

    totals = {"A": [0, 0], "B": [0, 0]}
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for order, (d1, b1, d2, b2) in pool.map(play, jobs):
            a, b = ("A", "B") if order == "ab" else ("B", "A")
            totals[a][0] += d1
            totals[a][1] += b1
            totals[b][0] += d2
            totals[b][1] += b2

    print(f"{len(jobs)} duels. Runs in {out_dir}")
    for name in ("A", "B"):
        deaths, bases = totals[name]
        print(f"{name}: {deaths} deaths, {bases} bases held at the end")


if __name__ == "__main__":
    main()
