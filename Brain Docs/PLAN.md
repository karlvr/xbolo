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
8. **Tournament games.** The simulator plays open, tournament and strict
   games. Duels are tournament games, because most people play them.
9. **Roads and trees.** The builder gets trees while the tank drives past
   forest, builds roads and bridges on the slow tiles that the tank crosses
   most, and keeps pillboxes off the tiles that the tank uses.
10. **Robot players.** `xbolo-brain` joins a game over the network as a
    robot player. The Robots menu of the app adds robot players to the
    current game, and each one records its game.

[ARCHITECTURE.md](ARCHITECTURE.md) describes the brain, and
[PROGRESS.md](PROGRESS.md) gives the results and the open problems.

## Next

1. **Learn from games against people.** Read the recordings of robot
   players in games against people, and fix what they show.
2. **Forts.** Three or more pillboxes around a base, or around a group of
   bases near each other, so that they cover each other. Then walls, and
   mines around them: the craters slow a tank that comes to take a
   pillbox. When an enemy tank comes near, shoot a friendly pillbox about 4
   times: each hit halves its fire interval, and it fires only at the
   nearest hostile tank. Then the builder repairs it.
3. **Builders.** Shoot an enemy builder, above all one that works on a
   tile near a base: a shell kills a builder where it explodes, and the
   builder drops the pillbox that it carries. Protect our own builder: check
   the whole walk for pillbox cover, not only its end, and do not drive into
   danger while the builder walks back. In 256 duels each robot lost its
   builder in about 1 game of 10.
4. **Shorter retreats.** A retreat and the refuel after it take about 36%
   of a duel. A better choice of the base to refuel on can cut that.
5. **Pillboxes earlier.** The brain attacks live pillboxes only after it
   has all the bases. Pillboxes cause 54.5% of the hits, and the brain does
   not attack a hostile base that a live pillbox covers. Test attacks on
   pillboxes earlier.
6. **Pillbox heat and targets.** A hit on a base also heats its owner's
   pillboxes within 8 tiles, and the estimate does not include that. A
   pillbox fires only at the nearest hostile tank, so a tank behind an
   enemy is safe from it.
7. **Death spots.** Paths avoid the places of the last 8 deaths, also after
   a death in a tank fight, where the place is not dangerous. Test them
   without fight deaths, with an expiry, or not at all.
8. **Defence.** Test the repairs of friendly pillboxes, and come back to
   bases that an enemy attacks.
9. **Better tank fights.** The fight settings make no clear difference, and
   turns to dodge shells did not help. Choose when to fight on from the hits
   that the tank gave.
10. **A learned part.** When hand-written rules for tank fights stop
   improving, train a small policy for them in duels in the simulator, and
   keep the classical brain for paths and goals.

## Rules for brain work

- Run the scenarios and the islands before and after each change, and save
  the results in `Simulator/Results` after each main change.
- When a change helps one scenario and hurts another, look at the traces of
  both before you choose.
- Judge a change in duels on 256 tournament games with the bases held over
  the game.
  When the difference is less than about 0.4 bases per game, play 256 more
  games on other seeds before you choose.
- A robot gets only what a player sees. The simulator may record more, for
  tests.
