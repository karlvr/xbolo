#!/usr/bin/env python3
"""Tunes the constants of the classical fight controller in the arena.

The search is a separable CMA-ES (a CMA-ES with a diagonal covariance, as
Ros and Hansen describe it) in plain Python. Each candidate plays fights in
the arena (`arena.py`) against a fixed opponent robot, and its fitness is its
score: the share of the games that it wins, a draw or a timeout counting a
half, with a small bonus for the hits that it lands over the hits that it takes.
All candidates of a generation play the same fights, so the difference between
two candidates has much less noise than the score of each. A new generation
plays new fights, so the search does not fit one set of fights.

The robot of the candidate must be built with the compilation condition
FIGHT_TUNING (`Simulator/build-tuning.sh`), so that it reads its constants from
the JSON file that the tool writes for each candidate.

The tool appends each generation to a log (JSON lines) and writes the mean of
the search distribution to a JSON file after each generation. `--resume`
reads the log and goes on from its last generation.

Usage:
  Simulator/tune-fight.py --sim SIM --robot TUNING_ROBOT --opponent BASELINE_ROBOT --out DIR
"""
import argparse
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

# The constants to tune: name, value before the search, lowest and highest value.
PARAMETERS = [
    ("minRange", 3.5, 1.5, 6.0),
    ("maxRange", 5.5, 2.5, 7.0),
    ("maxSpeed", 1.5, 0.0, 3.2),
    ("approachAngle", math.pi / 4, 0.2, 1.6),
    ("gunRangeMargin", 0.5, 0.0, 2.0),
    ("gunRaiseSlack", 0.25, 0.0, 1.5),
    ("gunLowerSlack", 0.75, 0.0, 2.5),
    ("hitRadius", 0.3, 0.15, 0.6),
    ("turnDeadband", 0.5, 0.1, 1.2),
    ("fireRangeSlack", 0.0, 0.0, 1.0),
    ("leadScale", 1.0, 0.3, 1.5),
    ("dodgeHitDistance", 0.6, 0.0, 1.2),
    ("dodgeHorizonMargin", 0.15, -0.3, 0.8),
]
NAMES = [p[0] for p in PARAMETERS]
INITIAL = [p[1] for p in PARAMETERS]
LOW = [p[2] for p in PARAMETERS]
HIGH = [p[3] for p in PARAMETERS]


def to_values(x):
    """Returns the constants for the point `x` of the unit cube, with the
    range of the controller kept in order."""
    values = {n: LOW[i] + min(1.0, max(0.0, x[i])) * (HIGH[i] - LOW[i]) for i, n in enumerate(NAMES)}
    values["maxRange"] = max(values["maxRange"], values["minRange"] + 0.3)
    return values


def to_point(values):
    return [(values[n] - LOW[i]) / (HIGH[i] - LOW[i]) for i, n in enumerate(NAMES)]


def evaluate(args, values, first_seed, work):
    """Plays the fights for the constants `values` and returns the fitness."""
    params = os.path.join(work, "params.json")
    with open(params, "w") as f:
        json.dump(values, f)
    runs = os.path.join(work, "runs")
    shutil.rmtree(runs, ignore_errors=True)
    results = arena.play_fights(args.sim, args.robot, args.opponent, args.fights, first_seed, arena.LAYOUTS, runs,
                                args.ticks, a_params=params, jobs=args.jobs)
    shutil.rmtree(runs, ignore_errors=True)
    score, balance = arena.fitness(results)
    return score + arena.DAMAGE_WEIGHT * balance, score


class SepCMA:
    """A separable CMA-ES that minimises, on the unit cube."""

    def __init__(self, mean, sigma, population, rng):
        n = len(mean)
        self.n, self.mean, self.sigma, self.rng = n, list(mean), sigma, rng
        self.lam = population
        mu = population // 2
        weights = [math.log(mu + 0.5) - math.log(i + 1) for i in range(mu)]
        total = sum(weights)
        self.weights = [w / total for w in weights]
        self.mu_eff = 1.0 / sum(w * w for w in self.weights)
        m = self.mu_eff
        self.c_sigma = (m + 2) / (n + m + 5)
        self.d_sigma = 1 + 2 * max(0.0, math.sqrt((m - 1) / (n + 1)) - 1) + self.c_sigma
        self.c_c = (4 + m / n) / (n + 4 + 2 * m / n)
        scale = (n + 2) / 3.0
        self.c1 = scale * 2 / ((n + 1.3) ** 2 + m)
        self.c_mu = min(1 - self.c1, scale * 2 * (m - 2 + 1 / m) / ((n + 2) ** 2 + m))
        self.p_sigma = [0.0] * n
        self.p_c = [0.0] * n
        self.c = [1.0] * n
        self.generation = 0
        self.chi_n = math.sqrt(n) * (1 - 1 / (4 * n) + 1 / (21 * n * n))

    def ask(self):
        self.zs = [[self.rng.gauss(0, 1) for _ in range(self.n)] for _ in range(self.lam)]
        self.ys = [[math.sqrt(self.c[i]) * z[i] for i in range(self.n)] for z in self.zs]
        return [[self.mean[i] + self.sigma * y[i] for i in range(self.n)] for y in self.ys]

    def tell(self, fitnesses):
        """Updates the distribution. Higher fitness is better."""
        n = self.n
        order = sorted(range(self.lam), key=lambda k: -fitnesses[k])[:len(self.weights)]
        y_w = [sum(w * self.ys[k][i] for w, k in zip(self.weights, order)) for i in range(n)]
        z_w = [sum(w * self.zs[k][i] for w, k in zip(self.weights, order)) for i in range(n)]
        self.mean = [self.mean[i] + self.sigma * y_w[i] for i in range(n)]
        # Keep the mean in the cube.
        self.mean = [min(1.0, max(0.0, v)) for v in self.mean]
        cs = self.c_sigma
        self.p_sigma = [(1 - cs) * self.p_sigma[i] + math.sqrt(cs * (2 - cs) * self.mu_eff) * z_w[i] for i in range(n)]
        norm = math.sqrt(sum(v * v for v in self.p_sigma))
        self.generation += 1
        h = 1.0 if norm / math.sqrt(1 - (1 - cs) ** (2 * self.generation)) < (1.4 + 2 / (n + 1)) * self.chi_n else 0.0
        cc = self.c_c
        self.p_c = [(1 - cc) * self.p_c[i] + h * math.sqrt(cc * (2 - cc) * self.mu_eff) * y_w[i] for i in range(n)]
        for i in range(n):
            rank_mu = sum(w * self.ys[k][i] ** 2 for w, k in zip(self.weights, order))
            self.c[i] = ((1 - self.c1 - self.c_mu) * self.c[i]
                         + self.c1 * (self.p_c[i] ** 2 + (1 - h) * cc * (2 - cc) * self.c[i])
                         + self.c_mu * rank_mu)
            self.c[i] = max(self.c[i], 1e-4)
        self.sigma *= math.exp(cs / self.d_sigma * (norm / self.chi_n - 1))
        self.sigma = min(self.sigma, 0.6)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", required=True, help="the xbolo-sim tool of the tuning build")
    p.add_argument("--robot", required=True, help="the robot bundle of the tuning build")
    p.add_argument("--opponent", required=True, help="the robot bundle that the candidates fight")
    p.add_argument("--out", required=True, help="the folder for the log and the results")
    p.add_argument("--generations", type=int, default=40)
    p.add_argument("--population", type=int, default=16)
    p.add_argument("--fights", type=int, default=240, help="the fights of each evaluation, two games each")
    p.add_argument("--first-seed", type=int, default=100000, help="the seed of the first fight of the search")
    p.add_argument("--sigma", type=float, default=0.25, help="the first step size, as a part of the range")
    p.add_argument("--ticks", type=int, default=2500)
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    p.add_argument("--seed", type=int, default=1, help="the seed of the search")
    p.add_argument("--resume", action="store_true")
    args = p.parse_args()

    os.makedirs(args.out, exist_ok=True)
    work = os.path.join(args.out, "work")
    os.makedirs(work, exist_ok=True)
    log_path = os.path.join(args.out, "log.jsonl")
    rng = random.Random(args.seed)
    cma = SepCMA(to_point(dict(zip(NAMES, INITIAL))), args.sigma, args.population, rng)
    start = 0
    if args.resume and os.path.exists(log_path):
        with open(log_path) as f:
            lines = [json.loads(line) for line in f]
        if lines:
            last = lines[-1]
            cma.mean, cma.sigma, cma.c = last["mean"], last["sigma"], last["c"]
            cma.p_sigma, cma.p_c, cma.generation = last["p_sigma"], last["p_c"], last["generation"]
            start = last["generation"]
    for generation in range(start, args.generations):
        began = time.time()
        first_seed = args.first_seed + generation * args.fights
        points = cma.ask()
        fits = []
        scores = []
        for point in points:
            fit, score = evaluate(args, to_values(point), first_seed, work)
            fits.append(fit)
            scores.append(score)
        reference_fit, reference_score = evaluate(args, to_values(cma.mean), first_seed, work)
        best = max(range(len(points)), key=lambda k: fits[k])
        cma.tell(fits)
        entry = {"generation": cma.generation, "firstSeed": first_seed, "meanScoreBefore": reference_score,
                 "bestScore": scores[best], "bestValues": to_values(points[best]),
                 "meanOfScores": sum(scores) / len(scores), "mean": cma.mean, "sigma": cma.sigma, "c": cma.c,
                 "p_sigma": cma.p_sigma, "p_c": cma.p_c, "meanValues": to_values(cma.mean),
                 "seconds": time.time() - began}
        with open(log_path, "a") as f:
            f.write(json.dumps(entry) + "\n")
        with open(os.path.join(args.out, "mean.json"), "w") as f:
            json.dump(to_values(cma.mean), f, indent=1)
        print(f"generation {cma.generation}: the mean before the update scored {reference_score:.3f}, the best "
              f"candidate {scores[best]:.3f}, the candidates {sum(scores) / len(scores):.3f} on average; "
              f"sigma {cma.sigma:.3f}; {time.time() - began:.0f} s", flush=True)


if __name__ == "__main__":
    main()
