#!/usr/bin/env python3
"""Runs the benchmark of a robot and prints one page of results.

The benchmark has these parts:

  speed     Everard Island alone, 24 seeds, in tournament and open games of
            60 minutes: the time to hold all bases, the time to hold all
            bases and all pillboxes, the pillboxes held at 30 minutes, and
            the deaths.
  takes     The scenarios in Takes/: the time to capture each pillbox, and
            the deaths.
  robust    The scenarios in Scenarios/ and the islands in Islands/: the runs
            that pass their expectations.
  barrage   Training Barrage in Maps/ alone, 4 seeds, in open games of 30
            minutes: the neutral pillboxes held at 10, 20 and 30 minutes,
            and the deaths.
  opponents With --opponent, tournament duels of 10 and 30 minutes and
            four-player games against each opponent robot: the mean
            difference per game of the bases held. This part takes about
            25 minutes for each opponent.

The tool saves the results to Results/benchmark-<date>-<commit>.json, so
that later runs can be compared with them.

Usage:
  Simulator/benchmark.py [--robot PATH] [--opponent PATH ...] [--parts speed,takes,robust,barrage]
"""
import argparse
import concurrent.futures
import datetime
import json
import os
import statistics
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
EVERARD = os.path.join(ROOT, "Shared", "Resources", "Everard Island.bmap")
BARRAGE = os.path.join(HERE, "Maps", "Training Barrage.map")
# The positions of the 4 pillboxes of the first player on Training Barrage.
# They are the given protection and do not count as targets.
BARRAGE_PROTECTION = {(125, 72), (142, 73), (144, 103), (126, 105)}
BARRAGE_MINUTES = (10, 20, 30)
TICKS_PER_MINUTE = 3000


def build_sim():
    out = subprocess.run([os.path.join(HERE, "build.sh")], capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit(out.stdout + out.stderr)
    return out.stdout.strip().splitlines()[-1]


def minutes(ticks):
    return None if ticks is None else ticks / TICKS_PER_MINUTE


def ownership_times(run_dir):
    """Returns (the tick at which the player first held every base, the tick
    at which it first held every base and every pillbox, the pillboxes held
    at 30 minutes, the pillboxes held at the end), from the events of a run.
    A carried pillbox counts as held. A time is None when the run did not get
    there."""
    bases, pills = {}, {}
    all_bases = all_owned = None
    pills_at_30 = held_pills = 0
    with open(os.path.join(run_dir, "events.jsonl")) as f:
        for line in f:
            e = json.loads(line)
            if e["event"] == "base":
                bases[e["base"]] = e["owner"]
            elif e["event"] == "pill":
                pills[e["pill"]] = e["owner"]
            else:
                continue
            held_pills = sum(o in ("friendly", "carried") for o in pills.values())
            if e["tick"] <= 30 * TICKS_PER_MINUTE:
                pills_at_30 = held_pills
            every_base = bases and all(o == "friendly" for o in bases.values())
            if every_base and all_bases is None:
                all_bases = e["tick"]
            if every_base and pills and held_pills == len(pills) and all_owned is None:
                all_owned = e["tick"]
    return all_bases, all_owned, pills_at_30, held_pills


def run_sim(sim, args, run_dir):
    os.makedirs(run_dir, exist_ok=True)
    subprocess.run([sim] + args + ["--out", run_dir], capture_output=True, text=True)
    trace = os.path.join(run_dir, "trace.jsonl")
    if os.path.exists(trace):
        os.remove(trace)
    with open(os.path.join(run_dir, "summary.json")) as f:
        return json.load(f)


def speed(sim, robot, out_dir, jobs, seeds):
    """Everard Island alone: the times to hold all bases, and all bases and pillboxes."""
    results = {}
    tasks = [(game_type, seed) for game_type in ("tournament", "open") for seed in seeds]

    def play(task):
        game_type, seed = task
        run_dir = os.path.join(out_dir, f"speed-{game_type}-{seed}")
        args = ["--map", EVERARD, "--seed", str(seed), "--ticks", str(60 * TICKS_PER_MINUTE), "--game-type", game_type]
        if robot:
            args += ["--robot", robot]
        summary = run_sim(sim, args, run_dir)
        return task, ownership_times(run_dir) + (summary["deaths"],)

    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        for task, value in pool.map(play, tasks):
            results.setdefault(task[0], []).append(value)
    report = {}
    for game_type, runs in results.items():
        bases = [r[0] for r in runs if r[0] is not None]
        owned = [r[1] for r in runs if r[1] is not None]
        report[game_type] = {
            "games": len(runs),
            "allBasesGames": len(bases),
            "allBasesMedianMinutes": minutes(statistics.median(bases)) if bases else None,
            "allBasesWorstMinutes": minutes(max(bases)) if bases else None,
            "allOwnedGames": len(owned),
            "allOwnedMedianMinutes": minutes(statistics.median(owned)) if owned else None,
            "pillsAt30Median": statistics.median(r[2] for r in runs),
            "pillsAt60Median": statistics.median(r[3] for r in runs),
            "pillCount": 16,
            "deaths": sum(r[4] for r in runs),
        }
    return report


def scenario_runs(sim, robot, directory, out_dir, jobs, game_type=None):
    """Runs the scenarios in `directory` with run-scenarios.py and returns its results."""
    save = os.path.join(out_dir, os.path.basename(directory) + ".json")
    command = [sys.executable, os.path.join(HERE, "run-scenarios.py"), "--sim", sim, "--dir", directory,
               "--out", os.path.join(out_dir, os.path.basename(directory)), "--save", save, "--jobs", str(jobs)]
    if robot:
        command += ["--robot", robot]
    if game_type:
        command += ["--game-type", game_type]
    subprocess.run(command, capture_output=True, text=True)
    with open(save) as f:
        return json.load(f)["results"]


def takes(sim, robot, out_dir, jobs):
    """The take scenarios: the tick of each pillbox capture, and the deaths."""
    report = {}
    for r in scenario_runs(sim, robot, os.path.join(HERE, "Takes"), out_dir, jobs):
        report[r["scenario"]] = {
            "captureMinutes": [round(minutes(c["tick"]), 2) for c in r.get("pillCaptures", [])],
            "deaths": r.get("deaths"),
            "passed": r.get("passed"),
        }
    return report


def robust(sim, robot, out_dir, jobs):
    """The scenarios and the islands: the runs that pass."""
    report = {}
    for name in ("Scenarios", "Islands"):
        results = scenario_runs(sim, robot, os.path.join(HERE, name), out_dir, jobs)
        report[name] = {"passed": sum(1 for r in results if r.get("passed")), "runs": len(results),
                        "deaths": sum(r.get("deaths", 0) for r in results)}
    return report


def barrage_held(run_dir):
    """Returns the neutral pillboxes held at each of BARRAGE_MINUTES, from the
    events of a run. The pillboxes of BARRAGE_PROTECTION do not count. A
    carried pillbox counts as held."""
    targets, owners, held = {}, {}, {}
    pending = list(BARRAGE_MINUTES)
    with open(os.path.join(run_dir, "events.jsonl")) as f:
        for line in f:
            e = json.loads(line)
            if e["event"] != "pill":
                continue
            while pending and e["tick"] > pending[0] * TICKS_PER_MINUTE:
                held[pending[0]] = sum(o in ("friendly", "carried") for o in owners.values())
                pending.pop(0)
            if e.get("initial") and (e["x"], e["y"]) not in BARRAGE_PROTECTION:
                targets[e["pill"]] = True
            if e["pill"] in targets:
                owners[e["pill"]] = e["owner"]
    for minute in pending:
        held[minute] = sum(o in ("friendly", "carried") for o in owners.values())
    return {minute: held[minute] for minute in BARRAGE_MINUTES}, len(targets)


def barrage(sim, robot, out_dir, jobs, seeds=(1, 2, 3, 4)):
    """Training Barrage alone: the neutral pillboxes held at 10, 20 and 30 minutes, and the deaths."""

    def play(seed):
        run_dir = os.path.join(out_dir, f"barrage-{seed}")
        args = ["--map", BARRAGE, "--game-type", "open", "--ticks", str(30 * TICKS_PER_MINUTE), "--seed", str(seed)]
        if robot:
            args += ["--robot", robot]
        summary = run_sim(sim, args, run_dir)
        held, count = barrage_held(run_dir)
        return {"seed": seed, "held": {str(m): n for m, n in held.items()}, "deaths": summary["deaths"], "pillCount": count}

    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        runs = list(pool.map(play, seeds))
    total = {str(m): sum(r["held"][str(m)] for r in runs) for m in BARRAGE_MINUTES}
    return {"runs": runs, "total": total, "deaths": sum(r["deaths"] for r in runs),
            "pillCount": runs[0]["pillCount"] if runs else 0}


def opponents(sim, robot, opponent_paths, out_dir, jobs):
    """Duels and four-player games against each opponent: the held difference per game."""
    report = {}
    for path in opponent_paths:
        name = os.path.basename(os.path.dirname(path)) or path
        entry = {}
        for label, extra in (("duels10", []), ("duels30", ["--scenario", os.path.join(out_dir, "duel30.json")])):
            if label == "duels30":
                with open(os.path.join(HERE, "Scenarios", "everard-duel.json")) as f:
                    scenario = json.load(f)
                scenario["ticks"] = 30 * TICKS_PER_MINUTE
                scenario["mapFile"] = EVERARD
                with open(os.path.join(out_dir, "duel30.json"), "w") as f:
                    json.dump(scenario, f)
            command = [sys.executable, os.path.join(HERE, "duel.py"), "--sim", sim, "--b", path, "--seeds", "128",
                       "--out", os.path.join(out_dir, f"{label}-{name}"), "--jobs", str(jobs)] + extra
            if robot:
                command += ["--a", robot]
            out = subprocess.run(command, capture_output=True, text=True).stdout.strip().splitlines()
            entry[label] = out[-1].replace("A minus B per game: ", "") if out else "failed"
        command = [sys.executable, os.path.join(HERE, "ffa.py"), "--sim", sim, "--b", path, "--seeds", "64",
                   "--out", os.path.join(out_dir, f"ffa-{name}"), "--jobs", str(jobs)]
        if robot:
            command += ["--a", robot]
        out = subprocess.run(command, capture_output=True, text=True).stdout.strip().splitlines()
        entry["fourPlayers"] = out[-1].replace("A minus B per game, as the first of four players: ", "") if out else "failed"
        report[name] = entry
    return report


def fmt(value, unit=""):
    if value is None:
        return "—"
    if isinstance(value, float):
        return f"{value:.1f}{unit}"
    return f"{value}{unit}"


def print_report(report):
    print(f"Benchmark of {report['robot']} at {report['commit']}, {report['date']}")
    if "speed" in report:
        print("\nEverard Island alone, 60 minutes:")
        print(f"  {'game type':<11} {'all bases':>27} {'all bases and pillboxes':>24} {'pillboxes at 30 / 60 min':>25} {'deaths':>7}")
        for game_type, s in report["speed"].items():
            bases = f"{s['allBasesGames']}/{s['games']}, {fmt(s['allBasesMedianMinutes'], ' min')} (worst {fmt(s['allBasesWorstMinutes'])})"
            owned = f"{s['allOwnedGames']}/{s['games']}, {fmt(s['allOwnedMedianMinutes'], ' min')}"
            held = f"{fmt(s['pillsAt30Median'])} / {fmt(s['pillsAt60Median'])}"
            print(f"  {game_type:<11} {bases:>27} {owned:>24} {held:>25} {s['deaths']:>7}")
    if "takes" in report:
        print("\nPillbox takes, minutes of each capture:")
        for name, t in sorted(report["takes"].items()):
            print(f"  {name:<14} {', '.join(f'{m:.1f}' for m in t['captureMinutes']) or 'none':<20} deaths {t['deaths']}")
    if "robust" in report:
        print("\nRobustness:")
        for name, r in report["robust"].items():
            print(f"  {name:<10} {r['passed']}/{r['runs']} pass, {r['deaths']} deaths")
    if "barrage" in report:
        b = report["barrage"]
        print(f"\nTraining Barrage alone, open games, neutral pillboxes held (of {b['pillCount']}):")
        print(f"  {'seed':<6} " + " ".join(f"{f'at {m} min':>9}" for m in BARRAGE_MINUTES) + f" {'deaths':>7}")
        for r in b["runs"]:
            print(f"  {r['seed']:<6} " + " ".join(f"{r['held'][str(m)]:>9}" for m in BARRAGE_MINUTES) + f" {r['deaths']:>7}")
        print(f"  {'total':<6} " + " ".join(f"{b['total'][str(m)]:>9}" for m in BARRAGE_MINUTES) + f" {b['deaths']:>7}")
    if "opponents" in report:
        print("\nAgainst opponents, bases held, difference per game:")
        for name, o in report["opponents"].items():
            print(f"  {name}: duels of 10 minutes {o['duels10']}; of 30 minutes {o['duels30']}; four players {o['fourPlayers']}")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", help="the xbolo-sim tool (default: build it with build.sh)")
    p.add_argument("--robot", help="the robot bundle (default: the Standard Autopilot next to the tool)")
    p.add_argument("--opponent", action="append", default=[], help="an opponent robot bundle; repeat for more")
    p.add_argument("--parts", default="speed,takes,robust,barrage", help="the parts to run (default: speed,takes,robust,barrage)")
    p.add_argument("--seeds", type=int, default=24, help="the seeds of the speed part (default 24)")
    p.add_argument("--out", help="the folder for the runs (default: a new temporary folder)")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4, help="the number of runs at the same time")
    p.add_argument("--no-save", action="store_true", help="do not save the results to Results/")
    args = p.parse_args()

    sim = args.sim or build_sim()
    out_dir = args.out or tempfile.mkdtemp(prefix="xbolo-benchmark-")
    os.makedirs(out_dir, exist_ok=True)
    parts = set(args.parts.split(","))
    if args.opponent:
        parts.add("opponents")
    commit = subprocess.run(["git", "-C", ROOT, "describe", "--always", "--dirty"], capture_output=True, text=True).stdout.strip()
    report = {"robot": args.robot or "Standard Autopilot next to the tool", "commit": commit,
              "date": datetime.date.today().isoformat()}
    if "speed" in parts:
        report["speed"] = speed(sim, args.robot, out_dir, args.jobs, range(1, args.seeds + 1))
    if "takes" in parts:
        report["takes"] = takes(sim, args.robot, out_dir, args.jobs)
    if "robust" in parts:
        report["robust"] = robust(sim, args.robot, out_dir, args.jobs)
    if "barrage" in parts:
        report["barrage"] = barrage(sim, args.robot, out_dir, args.jobs)
    if "opponents" in parts:
        report["opponents"] = opponents(sim, args.robot, args.opponent, out_dir, args.jobs)
    print_report(report)
    if not args.no_save:
        path = os.path.join(HERE, "Results", f"benchmark-{report['date']}-{commit}.json")
        with open(path, "w") as f:
            json.dump(report, f, indent=1)
        print(f"\nSaved to {os.path.relpath(path, ROOT)}. Runs in {out_dir}")


if __name__ == "__main__":
    main()
