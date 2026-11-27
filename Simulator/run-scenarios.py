#!/usr/bin/env python3
"""Runs the simulator scenarios and prints a table of the results.

Each scenario and seed runs in its own xbolo-sim process, in parallel. The
results can be saved to a JSON file and compared with an earlier file, so a
change to a robot shows what it made better or worse.

Usage:
  Simulator/run-scenarios.py [--sim PATH] [--out DIR] [--only NAME ...]
                             [--save FILE] [--compare FILE] [--jobs N]
"""
import argparse
import concurrent.futures
import glob
import json
import os
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))


def build_sim():
    """Builds xbolo-sim with build.sh and returns its path."""
    out = subprocess.run([os.path.join(HERE, "build.sh")], capture_output=True, text=True)
    if out.returncode != 0:
        sys.exit("build failed:\n" + out.stdout + out.stderr)
    return out.stdout.strip().splitlines()[-1]


def run_one(sim, robot, opponent_robot, game_type, scenario, seed, out_dir):
    """Runs one scenario with one seed and returns its summary."""
    name = os.path.splitext(os.path.basename(scenario))[0]
    run_dir = os.path.join(out_dir, f"{name}-{seed}")
    started = time.time()
    command = [sim, "--scenario", scenario, "--seed", str(seed), "--out", run_dir]
    if robot:
        command += ["--robot", robot]
    if opponent_robot:
        command += ["--opponent-robot", opponent_robot]
    if game_type:
        command += ["--game-type", game_type]
    proc = subprocess.run(command, capture_output=True, text=True)
    summary_path = os.path.join(run_dir, "summary.json")
    if proc.returncode != 0 or not os.path.exists(summary_path):
        return {"scenario": name, "seed": seed, "passed": False,
                "failures": [f"xbolo-sim exited with {proc.returncode}: {proc.stdout.strip()} {proc.stderr.strip()}"],
                "error": True, "dir": run_dir, "wall": time.time() - started}
    with open(summary_path) as f:
        s = json.load(f)
    s["seed"] = seed
    s["dir"] = run_dir
    s["wall"] = time.time() - started
    return s


def key(r):
    return f"{r['scenario']}#{r['seed']}"


def fmt_tick(t):
    return "-" if t is None or t < 0 else str(t)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", help="the xbolo-sim tool (default: build it with build.sh)")
    p.add_argument("--robot", help="the robot bundle (default: the Standard Autopilot next to the tool)")
    p.add_argument("--opponent-robot", help="the robot bundle of opponents in scenarios that have them (default: the robot)")
    p.add_argument("--out", help="the folder for the runs (default: a new temporary folder)")
    p.add_argument("--dir", default=os.path.join(HERE, "Scenarios"),
                   help="the folder of scenarios (default: Scenarios; Islands has generated islands)")
    p.add_argument("--only", nargs="*", help="run only these scenarios")
    p.add_argument("--save", help="save the results to this JSON file")
    p.add_argument("--compare", help="compare with the results in this JSON file")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4, help="the number of runs at the same time")
    p.add_argument("--game-type", choices=["open", "tournament", "strict"],
                   help="play every scenario in this game type (default: the type of each scenario)")
    args = p.parse_args()

    sim = args.sim or build_sim()
    out_dir = args.out or tempfile.mkdtemp(prefix="xbolo-scenarios-")
    os.makedirs(out_dir, exist_ok=True)

    scenarios = sorted(glob.glob(os.path.join(args.dir, "*.json")))
    if args.only:
        scenarios = [s for s in scenarios if os.path.splitext(os.path.basename(s))[0] in args.only]
    jobs = []
    for scenario in scenarios:
        with open(scenario) as f:
            seeds = json.load(f).get("seeds") or [1]
        jobs += [(scenario, seed) for seed in seeds]

    started = time.time()
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        results = list(pool.map(lambda j: run_one(sim, args.robot, args.opponent_robot, args.game_type, j[0], j[1], out_dir), jobs))
    results.sort(key=key)

    before = {}
    if args.compare:
        with open(args.compare) as f:
            before = {key(r): r for r in json.load(f)["results"]}

    print(f"{'scenario':<18} {'seed':>4} {'result':<6} {'capt':>4} {'first':>6} {'pills':>5} {'deaths':>6} {'stalled':>7} {'obstr':>6} {'dist':>7}  notes")
    for r in results:
        captures = r.get("captures", [])
        pill_captures = r.get("pillCaptures", [])
        first = r.get("firstCaptureTick", -1)
        note = "; ".join(r.get("failures", []))
        old = before.get(key(r))
        if old:
            changes = []
            if old.get("passed") != r.get("passed"):
                changes.append("now PASS" if r.get("passed") else "now FAIL")
            if len(old.get("captures", [])) != len(captures):
                changes.append(f"captures {len(old.get('captures', []))}->{len(captures)}")
            if len(old.get("pillCaptures", [])) != len(pill_captures):
                changes.append(f"pills {len(old.get('pillCaptures', []))}->{len(pill_captures)}")
            of = old.get("firstCaptureTick", -1)
            if of != first:
                changes.append(f"first {fmt_tick(of)}->{fmt_tick(first)}")
            if old.get("deaths") != r.get("deaths"):
                changes.append(f"deaths {old.get('deaths')}->{r.get('deaths')}")
            if changes:
                note = (note + " | " if note else "") + ", ".join(changes)
        print(f"{r['scenario']:<18} {r['seed']:>4} {'PASS' if r.get('passed') else 'FAIL':<6} {len(captures):>4} "
              f"{fmt_tick(first):>6} {len(pill_captures):>5} {r.get('deaths', '-'):>6} {r.get('stalledTicks', '-'):>7} "
              f"{r.get('obstructedTicks', '-'):>6} {r.get('distance', 0):>7.1f}  {note}")

    passed = sum(1 for r in results if r.get("passed"))
    total_captures = sum(len(r.get("captures", [])) for r in results)
    total_pills = sum(len(r.get("pillCaptures", [])) for r in results)
    print(f"\n{passed}/{len(results)} passed, {total_captures} captures, {total_pills} pillbox captures, "
          f"{sum(r.get('deaths', 0) for r in results)} deaths, {time.time() - started:.1f} s. Runs in {out_dir}")

    if args.save:
        # Leave out the local folders and times, which change from run to run.
        saved = [{k: v for k, v in r.items() if k not in ("dir", "wall", "wallSeconds", "ticksPerSecond")} for r in results]
        with open(args.save, "w") as f:
            json.dump({"date": time.strftime("%Y-%m-%d %H:%M:%S"), "results": saved}, f, indent=1)
            f.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
