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
6. **Opponents and islands.** Several robots in one simulated game, tank
   fights, paths with boats to other islands, and boats built on rivers.

[ARCHITECTURE.md](ARCHITECTURE.md) describes the brain, and
[PROGRESS.md](PROGRESS.md) gives the results and the open problems.

## Next

1. **Defence.** Repair friendly pillboxes, and come back to bases that an
   enemy attacks.
2. **Better tank fights.** Dodge across the line of fire, and choose when to
   fight on.
3. **More builder work.** Roads and bridges on routes that the tank uses
   often, and mines.
4. **A learned part.** When hand-written rules for tank fights stop
   improving, train a small policy for them in duels in the simulator, and
   keep the classical brain for paths and goals.

## Rules for brain work

- Run the scenarios and the islands before and after each change, and save
  the results in `Simulator/Results` after each main change.
- When a change helps one scenario and hurts another, look at the traces of
  both before you choose.
- A robot gets only what a player sees. The simulator may record more, for
  tests.
