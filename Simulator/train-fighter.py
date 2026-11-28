#!/usr/bin/env python3
"""Trains the fight network of NeuralFightController in the arena.

The search is an evolution strategy with mirrored samples (as Salimans and
others describe it in 2017) in plain Python. Each generation draws `--pairs`
random directions, and plays the network on both sides of each direction in
arena fights (`arena.py`) against a pool of opponents. The ranks of the
fitnesses give the direction of the step, and Adam sets its size. The
fitness is the score of the network (the share of the games that it wins, a
draw or a timeout counting a half) with a small bonus for the balance of its
hits (`arena.fitness`). All candidates of a generation play the same fights,
so the difference between two candidates has much less noise than the score
of each. A new generation plays new fights.

The network adds its outputs to the choice of the classical controller (see
NeuralFightController.swift). The output layer starts at 0, so the search
starts from the classical controller. `--params` gives the values of the
classical controller of the network, as for `tune-fight.py`.

Each `--opponent` is a robot bundle, optionally with the values of its
classical controller and a fight network, as ROBOT, ROBOT::PARAMS or
ROBOT::PARAMS::NET (PARAMS may be empty). The fights of a generation go to
the opponents in turn. One opponent is easy to beat with one trick: a network
that always brakes wins all fights against the tuned classical controller,
so give several.

Each `--check-every` generations, the current network plays a fixed set of
`--check-fights` fights, the same each time. The best network by this check
goes to best.json. The tool appends each generation to log.jsonl, writes the
current network to network.json and its state to state.json. `--resume`
goes on from state.json.

The robot must be built with the compilation condition FIGHT_TUNING
(`Simulator/build-tuning.sh`).

Usage:
  Simulator/train-fighter.py --sim SIM --robot TUNING_ROBOT --opponent ROBOT[::PARAMS[::NET]] ...
                             --out DIR [--params JSON]
"""
import argparse
import concurrent.futures
import json
import math
import os
import random
import shutil
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import arena  # noqa: E402

# The shape of the network. INPUTS must be FightFeatures.count and OUTPUTS
# FightChoice.optionCount in NeuralFightController.swift. A robot stops on a
# network of another shape.
INPUTS = 43
OUTPUTS = 11
# The first seed of the fights of the check. They are far from the seeds of
# the generations.
CHECK_FIRST_SEED = 900000


def parameter_count(hidden):
    return hidden * INPUTS + hidden + OUTPUTS * hidden + OUTPUTS


def initial_parameters(hidden, rng):
    """Returns random weights for the hidden layer and zeros for its biases and
    for the output layer, in the order of FightNetwork."""
    scale = 1.0 / math.sqrt(INPUTS)
    weights = [rng.gauss(0.0, scale) for _ in range(hidden * INPUTS)]
    return weights + [0.0] * (hidden + OUTPUTS * hidden + OUTPUTS)


def write_network(path, hidden, parameters):
    with open(path, "w") as f:
        json.dump({"inputs": INPUTS, "hidden": hidden, "outputs": OUTPUTS, "parameters": parameters}, f)


def parse_opponent(spec):
    """Returns (robot, params, net) of an `--opponent`, with None for a
    missing part."""
    parts = spec.split("::")
    if len(parts) > 3:
        raise SystemExit(f"too many parts in --opponent {spec}")
    parts += [""] * (3 - len(parts))
    return tuple(part or None for part in parts)


def evaluate(args, networks, first_seed, fights, work):
    """Plays each network of `networks` (JSON files) in the same `fights`
    fights, all in one pool of jobs, and returns the fitness and the score of
    each. Fight i goes to opponent i modulo the number of opponents. Stops the
    tool when more than half of the games crash, as they do when the network
    does not fit the robot."""
    plan = [(n, first_seed + i, arena.LAYOUTS[i % len(arena.LAYOUTS)], args.opponents[i % len(args.opponents)])
            for n in range(len(networks)) for i in range(fights)]
    runs = os.path.join(work, "runs")
    shutil.rmtree(runs, ignore_errors=True)

    def play(item):
        n, seed, layout, (opponent, opponent_params, opponent_net) = item
        fight = arena.make_fight(seed, layout)
        base = os.path.join(runs, f"{n}-{layout}-{seed}")
        ab = arena.play_game(args.sim, args.robot, opponent, fight, seed, base + "-ab", args.ticks,
                             args.params, opponent_params, False, networks[n], opponent_net)
        ba = arena.play_game(args.sim, opponent, args.robot, fight, seed, base + "-ba", args.ticks,
                             opponent_params, args.params, False, opponent_net, networks[n])
        shutil.rmtree(base + "-ab", ignore_errors=True)
        shutil.rmtree(base + "-ba", ignore_errors=True)
        return n, (layout, ab, ba)

    results = [[] for _ in networks]
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for n, result in pool.map(play, plan):
            results[n].append(result)
    shutil.rmtree(runs, ignore_errors=True)
    games = sum(2 * len(r) for r in results)
    crashes = sum((ab.winner == "crash") + (ba.winner == "crash") for r in results for _, ab, ba in r)
    if crashes * 2 > games:
        raise SystemExit(f"{crashes} of {games} games crashed: check that the network fits the robot "
                         f"({INPUTS} inputs, {OUTPUTS} outputs) and that the robot is a tuning build")
    out = []
    for r in results:
        score, balance = arena.fitness(r)
        out.append((score + arena.DAMAGE_WEIGHT * balance, score))
    return out


def centred_ranks(values):
    """Returns the ranks of `values` scaled to -0.5 (the lowest) to 0.5."""
    order = sorted(range(len(values)), key=lambda k: values[k])
    ranks = [0.0] * len(values)
    for rank, k in enumerate(order):
        ranks[k] = rank / (len(values) - 1) - 0.5
    return ranks


class Adam:
    """Adam for a step up the gradient, with weight decay."""

    def __init__(self, n, rate, decay, beta1=0.9, beta2=0.999):
        self.rate, self.decay, self.beta1, self.beta2 = rate, decay, beta1, beta2
        self.m = [0.0] * n
        self.v = [0.0] * n
        self.t = 0

    def step(self, theta, gradient):
        self.t += 1
        b1, b2 = self.beta1, self.beta2
        correction = math.sqrt(1 - b2 ** self.t) / (1 - b1 ** self.t)
        for j, g in enumerate(gradient):
            self.m[j] = b1 * self.m[j] + (1 - b1) * g
            self.v[j] = b2 * self.v[j] + (1 - b2) * g * g
            theta[j] += self.rate * (correction * self.m[j] / (math.sqrt(self.v[j]) + 1e-8) - self.decay * theta[j])


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", required=True, help="the xbolo-sim tool of the tuning build")
    p.add_argument("--robot", required=True, help="the robot bundle of the tuning build")
    p.add_argument("--opponent", action="append", required=True,
                   help="an opponent as ROBOT, ROBOT::PARAMS or ROBOT::PARAMS::NET; give several")
    p.add_argument("--params", help="the values (JSON) of the classical controller of the network")
    p.add_argument("--out", required=True, help="the folder for the log and the networks")
    p.add_argument("--hidden", type=int, default=24, help="the hidden units (default 24)")
    p.add_argument("--generations", type=int, default=200)
    p.add_argument("--pairs", type=int, default=24, help="the mirrored pairs of candidates of a generation (default 24)")
    p.add_argument("--fights", type=int, default=96, help="the fights of each candidate, two games each (default 96)")
    p.add_argument("--sigma", type=float, default=0.1, help="the size of the random changes (default 0.1)")
    p.add_argument("--rate", type=float, default=0.02, help="the step size of Adam (default 0.02)")
    p.add_argument("--decay", type=float, default=0.005, help="the weight decay (default 0.005)")
    p.add_argument("--check-every", type=int, default=10, help="the generations between checks (default 10)")
    p.add_argument("--check-fights", type=int, default=240, help="the fights of a check (default 240)")
    p.add_argument("--first-seed", type=int, default=200000, help="the seed of the first fight of the search")
    p.add_argument("--ticks", type=int, default=2500)
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    p.add_argument("--seed", type=int, default=1, help="the seed of the search")
    p.add_argument("--resume", action="store_true")
    args = p.parse_args()
    args.opponents = [parse_opponent(spec) for spec in args.opponent]

    os.makedirs(args.out, exist_ok=True)
    work = os.path.join(args.out, "work")
    os.makedirs(work, exist_ok=True)
    state_path = os.path.join(args.out, "state.json")
    n = parameter_count(args.hidden)
    adam = Adam(n, args.rate, args.decay)
    if args.resume and os.path.exists(state_path):
        with open(state_path) as f:
            state = json.load(f)
        theta, adam.m, adam.v, adam.t = state["theta"], state["m"], state["v"], state["t"]
        start, best_check = state["generation"], state["bestCheck"]
    else:
        theta = initial_parameters(args.hidden, random.Random(args.seed))
        start, best_check = 0, None

    for generation in range(start, args.generations):
        began = time.time()
        rng = random.Random(args.seed * 1000003 + generation)
        directions = [[rng.gauss(0.0, 1.0) for _ in range(n)] for _ in range(args.pairs)]
        paths = []
        for k, eps in enumerate(directions):
            for sign in (1, -1):
                path = os.path.join(work, f"candidate-{k}-{'p' if sign > 0 else 'm'}.json")
                write_network(path, args.hidden, [t + sign * args.sigma * e for t, e in zip(theta, eps)])
                paths.append(path)
        current = os.path.join(work, "current.json")
        write_network(current, args.hidden, theta)
        first_seed = args.first_seed + generation * args.fights
        results = evaluate(args, paths + [current], first_seed, args.fights, work)
        fits = [r[0] for r in results[:-1]]
        scores = [r[1] for r in results[:-1]]
        current_score = results[-1][1]

        ranks = centred_ranks(fits)
        gradient = [0.0] * n
        for k, eps in enumerate(directions):
            weight = (ranks[2 * k] - ranks[2 * k + 1]) / (2 * args.pairs * args.sigma)
            for j, e in enumerate(eps):
                gradient[j] += weight * e
        adam.step(theta, gradient)

        entry = {"generation": generation + 1, "firstSeed": first_seed, "scoreBefore": current_score,
                 "meanOfScores": sum(scores) / len(scores), "bestScore": max(scores),
                 "norm": math.sqrt(sum(t * t for t in theta))}
        if (generation + 1) % args.check_every == 0:
            write_network(current, args.hidden, theta)
            check = evaluate(args, [current], CHECK_FIRST_SEED, args.check_fights, work)[0][1]
            entry["check"] = check
            if best_check is None or check > best_check:
                best_check = check
                write_network(os.path.join(args.out, "best.json"), args.hidden, theta)
        entry["seconds"] = time.time() - began
        with open(os.path.join(args.out, "log.jsonl"), "a") as f:
            f.write(json.dumps(entry) + "\n")
        write_network(os.path.join(args.out, "network.json"), args.hidden, theta)
        with open(state_path, "w") as f:
            json.dump({"generation": generation + 1, "theta": theta, "m": adam.m, "v": adam.v, "t": adam.t,
                       "bestCheck": best_check}, f)
        line = (f"generation {generation + 1}: the network before the step scored {current_score:.3f}, the "
                f"candidates {sum(scores) / len(scores):.3f} on average, the best {max(scores):.3f}")
        if "check" in entry:
            line += f"; check {entry['check']:.3f}"
        print(line + f"; {entry['seconds']:.0f} s", flush=True)


if __name__ == "__main__":
    main()
