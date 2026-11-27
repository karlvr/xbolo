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
7. **Duel statistics.** 256 duels in 4 minutes, the bases held over the game
   with standard errors, the source of each hit, and the faster risk
   profile for games with opponents that these showed.

[ARCHITECTURE.md](ARCHITECTURE.md) describes the brain, and
[PROGRESS.md](PROGRESS.md) gives the results and the open problems.

## Next

1. **Shorter retreats.** A retreat and the refuel after it take about 36%
   of a duel. A better choice of the base to refuel on can cut that.
2. **Defence.** Test the repairs of friendly pillboxes, and come back to
   bases that an enemy attacks.
3. **Better tank fights.** The fight settings make no clear difference, and
   turns to dodge shells did not help. Choose when to fight on from the hits
   that the tank gave.
4. **More builder work.** Roads and bridges on routes that the tank uses
   often, and mines.
5. **A learned part.** When hand-written rules for tank fights stop
   improving, train a small policy for them in duels in the simulator, and
   keep the classical brain for paths and goals.

## Rules for brain work

- Run the scenarios and the islands before and after each change, and save
  the results in `Simulator/Results` after each main change.
- When a change helps one scenario and hurts another, look at the traces of
  both before you choose.
- Judge a change in duels on 256 games with the bases held over the game.
  When the difference is less than about 0.4 bases per game, play 256 more
  games on other seeds before you choose.
- A robot gets only what a player sees. The simulator may record more, for
  tests.
