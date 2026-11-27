#!/usr/bin/env python3
"""Generates random island scenarios for the simulator.

Each island has sea around it, grass with patches of forest, swamp and
rubble, a river, roads between its bases, a few walled buildings, neutral
bases, pillboxes near some bases and a start at sea next to the coast. The
generator checks that the start can reach every base. A seed gives the same
island every time, so a set of islands is a fixed test of how well a robot
does on maps that it was not tuned for.

Usage:
  Simulator/generate-islands.py [--count N] [--first-seed S] [--out DIR]
"""
import argparse
import collections
import json
import math
import os
import random

WIDTH, HEIGHT = 72, 56
PASSABLE = set(".=T%:o~bmBP")


def blob(grid, rng, cx, cy, radius, char, on):
    """Paints a rough disc of `char` over the cells that are in `on`."""
    for y in range(max(1, cy - radius), min(HEIGHT - 1, cy + radius + 1)):
        for x in range(max(1, cx - radius), min(WIDTH - 1, cx + radius + 1)):
            d = math.hypot(x - cx, y - cy) + rng.uniform(-1.2, 1.2)
            if d <= radius and grid[y][x] in on:
                grid[y][x] = char


def island(rng):
    """Returns a grid of sea with one rough island on it."""
    grid = [["-"] * WIDTH for _ in range(HEIGHT)]
    cx, cy = WIDTH / 2, HEIGHT / 2
    rx, ry = rng.uniform(24, 31), rng.uniform(18, 23)
    bumps = [(rng.uniform(0, 2 * math.pi), rng.uniform(0.08, 0.2), rng.randint(2, 5)) for _ in range(4)]
    for y in range(HEIGHT):
        for x in range(WIDTH):
            a = math.atan2(y - cy, x - cx)
            r = 1 + sum(amp * math.sin(k * a + ph) for ph, amp, k in bumps)
            if ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= r * r * 0.9:
                grid[y][x] = "."
    return grid


def land_cells(grid):
    return [(x, y) for y in range(HEIGHT) for x in range(WIDTH) if grid[y][x] == "."]


def river(grid, rng):
    """Cuts a winding river one or two tiles wide across the island."""
    x = rng.randint(WIDTH // 4, 3 * WIDTH // 4)
    y = 0
    wide = rng.random() < 0.5
    while y < HEIGHT:
        for dx in (0, 1) if wide else (0,):
            if 0 < x + dx < WIDTH - 1 and grid[y][x + dx] != "-":
                grid[y][x + dx] = "~"
        y += 1
        x += rng.choice((-1, 0, 0, 1))


def road(grid, a, b):
    """Lays an L-shaped road from a to b, with bridges over the river."""
    (x0, y0), (x1, y1) = a, b
    for x in range(min(x0, x1), max(x0, x1) + 1):
        if grid[y0][x] not in "-#BPs":
            grid[y0][x] = "="
    for y in range(min(y0, y1), max(y0, y1) + 1):
        if grid[y][x1] not in "-#BPs":
            grid[y][x1] = "="


def building(grid, rng):
    """Places a walled rectangle with one opening, on land."""
    w, h = rng.randint(4, 8), rng.randint(4, 7)
    for _ in range(40):
        x, y = rng.randint(2, WIDTH - w - 3), rng.randint(2, HEIGHT - h - 3)
        cells = [(x + i, y + j) for j in range(h) for i in range(w)]
        if all(grid[cy][cx] in ".T%:" for cx, cy in cells):
            for cx, cy in cells:
                edge = cx in (x, x + w - 1) or cy in (y, y + h - 1)
                grid[cy][cx] = "#" if edge else "."
            side = rng.choice("nsew")
            ox = x + w // 2 if side in "ns" else (x if side == "w" else x + w - 1)
            oy = y + h // 2 if side in "ew" else (y if side == "n" else y + h - 1)
            grid[oy][ox] = "."
            return (x + 1 + rng.randint(0, w - 3), y + 1 + rng.randint(0, h - 3))
    return None


def reachable(grid, start):
    """Returns the cells that a tank can reach from a start at sea."""
    seen = {start}
    queue = collections.deque([start])
    while queue:
        x, y = queue.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nx, ny = x + dx, y + dy
            if 0 <= nx < WIDTH and 0 <= ny < HEIGHT and (nx, ny) not in seen:
                c = grid[ny][nx]
                # From the start the tank is in a boat, so the sea is open too.
                if c in PASSABLE or c in "-s":
                    seen.add((nx, ny))
                    queue.append((nx, ny))
    return seen


def generate(seed):
    rng = random.Random(seed)
    for _ in range(50):
        grid = island(rng)
        land = land_cells(grid)
        for char, count, size in (("T", rng.randint(3, 6), (3, 6)), ("%", rng.randint(1, 3), (2, 4)),
                                  (":", rng.randint(1, 3), (2, 3)), ("o", rng.randint(0, 2), (1, 2))):
            for _ in range(count):
                cx, cy = rng.choice(land)
                blob(grid, rng, cx, cy, rng.randint(*size), char, set("."))
        river(grid, rng)
        inside = [b for b in (building(grid, rng) for _ in range(rng.randint(1, 3))) if b]

        land = [(x, y) for (x, y) in land_cells(grid)]
        nbases = rng.randint(4, 8)
        bases = list(inside[:1])
        while len(bases) < nbases:
            c = rng.choice(land)
            if all(math.hypot(c[0] - b[0], c[1] - b[1]) >= 10 for b in bases):
                bases.append(c)
        for a, b in zip(bases, bases[1:]):
            road(grid, a, b)
        for x, y in bases:
            grid[y][x] = "B"
        npills = rng.randint(2, 5)
        for x, y in rng.sample(bases, min(npills, len(bases))):
            for _ in range(20):
                px, py = x + rng.randint(-4, 4), y + rng.randint(-4, 4)
                if 0 < px < WIDTH - 1 and 0 < py < HEIGHT - 1 and grid[py][px] in ".T%:" and math.hypot(px - x, py - y) >= 2.5:
                    grid[py][px] = "P"
                    break

        # A start at sea next to the coast, facing the land.
        coast = [(x, y) for y in range(1, HEIGHT - 1) for x in range(1, WIDTH - 1)
                 if grid[y][x] == "-" and any(grid[y + dy][x + dx] in "." for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))]
        if not coast:
            continue
        sx, sy = rng.choice(coast)
        dx, dy = next((dx, dy) for dx, dy in ((1, 0), (0, -1), (-1, 0), (0, 1)) if grid[sy + dy][sx + dx] == ".")
        start_dir = {(1, 0): 0, (0, -1): 4, (-1, 0): 8, (0, 1): 12}[(dx, dy)]
        grid[sy][sx] = "s"

        seen = reachable(grid, (sx, sy))
        if all(b in seen for b in bases):
            return grid, start_dir, len(bases)
    raise RuntimeError(f"no valid island for seed {seed}")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--count", type=int, default=12)
    p.add_argument("--first-seed", type=int, default=1)
    p.add_argument("--out", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "Islands"))
    args = p.parse_args()
    os.makedirs(args.out, exist_ok=True)
    for seed in range(args.first_seed, args.first_seed + args.count):
        grid, start_dir, nbases = generate(seed)
        rows = ["".join(r) for r in grid]
        obj = {
            "description": f"Random island {seed}: capture at least half of its {nbases} neutral bases in 5 minutes with at most 3 deaths.",
            "origin": [90, 100],
            "startDir": start_dir,
            "ticks": 15000,
            "expect": {"captures": (nbases + 1) // 2, "maxDeaths": 3},
        }
        path = os.path.join(args.out, f"island-{seed:02d}.json")
        with open(path, "w") as f:
            f.write("{\n")
            for k, v in obj.items():
                f.write(f"  {json.dumps(k)}: {json.dumps(v)},\n")
            f.write('  "map": [\n' + ",\n".join("    " + json.dumps(r) for r in rows) + "\n  ]\n}\n")
    print(f"wrote {args.count} islands to {args.out}")


if __name__ == "__main__":
    main()
