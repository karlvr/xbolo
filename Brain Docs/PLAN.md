# Brain Development Plan

## Done

1. **Foundation.** World model, A* paths, steering, aiming, shell dodging and
   stuck detection, in `Standard Autopilot/Foundation`.
2. **Base Collector brain.** Captures bases, explores, refuels and keeps out
   of danger.
3. **Simulator.** `xbolo-sim`, scenarios and random islands, to test each
   change against the last.
4. **Robot interface version 3.** What a player sees, as exact numbers.
5. **Pillboxes, walls and the builder.** Sorties against pillboxes, paths
   through walls, and captured pillboxes put down around bases.

[ARCHITECTURE.md](ARCHITECTURE.md) describes the brain, and
[PROGRESS.md](PROGRESS.md) gives the results and the open problems.

## Next

1. **Several robots in one simulated game.** The engine keeps the client in
   one global structure, so each robot needs its own process. The server
   needs a datagram socket for each local player.
2. **Fights between tanks.** Aim at moving tanks, dodge their shells, and
   defend bases and pillboxes.
3. **More builder work.** Roads and bridges on routes that the tank uses
   often, repairs of friendly pillboxes, and mines.
4. **A learned part.** When hand-written rules for tank fights stop
   improving, train a small policy for them in the simulator, and keep the
   classical brain for paths and goals.

## Rules for brain work

- Run the scenarios and the islands before and after each change, and save
  the results in `Simulator/Results` after each main change.
- When a change helps one scenario and hurts another, look at the traces of
  both before you choose.
- A robot gets only what a player sees. The simulator may record more, for
  tests.
