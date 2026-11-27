# Robot progress report

This report covers the work on the robot brain on the branch
`claude/brain-on-develop`, from the simulator to duels between robots.

## Summary

- **Simulator.** `xbolo-sim` plays a robot on a map, alone or against
  opponent robots, more than 100 times faster than real time, and gives the
  same game for the same seed. 19 scenarios, 48 random islands, a scenario
  runner and a duel runner test each change. See
  [Simulator/README.md](../Simulator/README.md).
- **Interface version 3.** A robot gets what a player sees, as exact numbers:
  the exact angle, speed and heading of the tank, the gun, the builder, the
  lists of pillboxes, bases and players, chat, and the tick. It can send chat
  messages and leave alliances. Version 2 robots work without changes. See
  [INTERFACE.md](INTERFACE.md).
- **Brain.** The robot captures every base on Everard Island and on 48
  random islands, attacks and captures pillboxes, puts them down to defend
  its bases, shoots through walls on its way, fights enemy tanks, takes a
  boat to other islands, and builds a boat when it needs one. In duels it
  now holds clearly more bases than the three earlier robots that the
  duels test.

| Test | Original brain | Now |
|---|---|---|
| Small scenarios | 0 of 12 pass | 32 of 32 runs pass, in 19 scenarios |
| Everard Island, 10 minutes, 8 seeds | 2 bases in 3 seeds, 5 deaths | 88 of 88 bases, 6 deaths |
| Everard Island, 30 minutes, 8 seeds | — | 88 of 88 bases, 59 pillboxes, 18 deaths |
| 12 islands, 5 minutes | 44 bases, 97 deaths | 78 of 78 bases, all 12 pass |
| 24 islands used in tuning, 5 minutes | — | 149 of 149 bases, 47 of 75 pillboxes, 6 deaths |
| 24 other islands, 5 minutes, not tuned | — | 141 of 141 bases, 47 of 91 pillboxes, 13 deaths |

The robot captures all 11 bases of Everard Island in a median of 4.3
minutes.

## Duels

`Simulator/duel.py` plays duels of 10 minutes on Everard Island, 128 seeds
in each direction, 256 games in all. It takes about 4 minutes.

The bases at the end of one duel vary much: a small event early in a game
changes the rest of it. So the table gives the mean difference between the
two robots of the bases that each held over the whole game, with its
standard error. A difference of less than about 0.4 bases per game is not
clear.

| Robot | Opponent | Deaths | Opponent deaths | Bases at the end | Bases held, difference per game |
|---|---|---|---|---|---|
| Before the risk changes | With boats and repairs | 557 | 405 | 1434 against 1342 | +0.16 ± 0.19 |
| Retreat at 10 armour | With boats and repairs | 619 | 460 | 1453 against 1340 | +0.39 ± 0.18 |
| Now | With boats and repairs | 683 | 458 | 1526 against 1267 | +0.64 ± 0.18 |
| Now | With fights | 625 | 467 | 1529 against 1242 | +0.71 ± 0.17 |
| Now | Before fights | 278 | 740 | 1552 against 1244 | +0.86 ± 0.17 |

On 128 other seeds, the robot now holds +0.83 ± 0.18 bases per game more
than the robot with boats and repairs, against +0.16 ± 0.18 before the
risk changes.

## What changed

### Simulator and tests

- The engine's client and server can run in one process without the
  network, one tick at a time. The app works as before.
- `xbolo-sim` writes a trace, events, a summary, a map picture and frames.
  `run-scenarios.py` runs scenarios in parallel and compares results.
- Scenarios test one skill each: steering, corners, forest, rivers, boats,
  walls, hostile bases, pillboxes. `everard-island` and `everard-pills` test
  a real map. `generate-islands.py` makes random islands.
- The simulator counts base and pillbox captures and placed pillboxes, and
  it records the real fire interval of each pillbox, to test the robot's
  estimates.
- `--dump-tiles` prints the map that the player saw around a point.
- Opponent robots each run in their own process, and the first process
  relays the tank updates between them. Each opponent writes its deaths and
  lost armour. `duel.py` plays duels in both directions.
- A `hit` event records each hit on the tank, with the distances to the
  nearest enemy tank and to the nearest live pillbox that is not the
  player's. They show what likely fired.

### Robot interface

Version 3 follows the rule of the original Bolo brain interface: a robot
gets what a player sees, and nothing more. The new fields replace guesses:
the brain no longer scans 65,536 tiles on each tick to find bases and
pillboxes, and it knows which bases and pillboxes it has not seen.

### Brain

- **Steering.** Pure pursuit along the path, corner speeds from the turn
  radius on each terrain, and braking in time for corners and arrivals.
- **Danger.** The real pillbox range and cover, more danger for hot
  pillboxes and for a damaged tank, and refuel bases out of pillbox range.
- **Pillbox attacks.** Short sorties from the edge of the gun's reach, with
  an estimate of each pillbox's fire interval. See
  [ARCHITECTURE.md](ARCHITECTURE.md).
- **Walls.** Paths can go through walls, which the tank shoots to rubble.
- **Builder.** The builder puts captured pillboxes around friendly bases and
  gets trees.
- **Tank fights.** The brain aims where its shell meets an enemy tank, keeps
  3.5 to 5.5 tiles away, and attacks a hostile base only when no pillbox
  covers it.
- **Boats.** Paths can lead back to a boat and across the sea, landings go
  through rivers to keep the boat, and the builder builds a boat on a river
  when the tank needs one.
- **Exploration.** The brain explores only while bases or pillboxes are
  unseen, and it goes where the most unknown map is near.
- **Safety.** No attacks on pillboxes near spawn points, a careful approach
  to bases on the coast, no refuelling on an empty base, more danger near
  the places where the tank died, and a hostile base that stops the tank
  closes for a minute.
- **Risk with opponents.** In a game with opponents, the tank retreats to
  refuel at 10 armour, not 15, and a damaged tank fears pillboxes at most
  twice as much as an undamaged one, not 8 times. A respawn gives full
  stocks after 3 seconds, so in a race for bases a long trip to a base or a
  long detour costs more than the risk of a death. Alone, the brain plays as
  before.
- **Blocked ways.** An enemy tank that stops the tank, for example on a road
  between walls or in front of a base, closes its tile to paths for 10
  seconds, so that the path goes around it. Before, two tanks could push
  against each other for minutes.
- **Structure.** The brain is in seven files: the state machine, and one
  file each for exploration, pillboxes, fights, the builder, walls and
  boats.

### Engine fixes that change normal play

These fixes change the game in the app too:

- **Chat.** A chat message of 256 bytes or more made the server disconnect
  the player. The client now cuts the text.
- **Pillbox heat.** A hit on an owned base heated the allied pillboxes near
  it, but the server then limited the interval of pillbox −1, outside the
  array. So it wrote outside the array, and the interval of those pillboxes
  could fall below the minimum.
- **Builder default.** A robot command asked the builder for a tree at tile
  (0, 0) by default. It did nothing, but the default is now no task.

The engine does not count kills: `client.kills` stays 0, also in the app's
status panel. This report does not change that.

## What hits the tank

In 128 duels of the robot with the retreat at 10 armour against the robot
with boats and repairs, the `hit` events show these sources of the 5,327
hits on the robot:

| Source | Share of hits |
|---|---|
| A pillbox, with no enemy tank near | 54.5% |
| An enemy tank, with no pillbox near | 38.4% |
| Both near | 4.5% |
| Neither near, or a mine | 2.7% |

The largest groups are pillbox hits on the way to a base (27% of all hits),
tank hits during a retreat (14%) and tank hits in a fight (12%). Most
pillbox hits on the way to a base come from 1 to 4 tiles: the paths pass
near pillboxes, because the danger cost of a path is low at full armour.

## Decisions

- **No neural network yet.** The classical brain improves fast with the
  simulator, and each fault so far was a clear bug or a wrong model of the
  game. A learned part is worth it only for a skill where hand-written rules
  stop improving, such as fights between tanks.
- **Sorties for pillboxes.** A lone tank cannot kill a full pillbox in one
  fight, and a turn away under fire costs more than the fight. So the tank
  fires from the edge of its reach and lets the hits push it out.
- **Pillboxes against deaths.** More aggressive sorties capture more
  pillboxes and die more: about one more pillbox for each more death at the
  margin. The brain keeps at most 30 armour for the way out, between the
  two ends.
- **The simulator records hidden values.** The fire interval of a pillbox
  and the source of a hit are in the events only to test the robot. The
  robot does not get them.
- **Duels both ways, against more than one robot.** One change helped
  against one earlier robot and hurt against another: closing all hostile
  bases to paths. So each duel change is tested in both directions against
  two earlier robots.
- **Speed before safety in duels.** In duels, a robot that spends less time
  on the way to bases holds more bases, even when it dies more. A retreat
  at 10 armour holds more bases, and a retreat at 20 holds fewer. A higher
  danger weight for paths saves armour but holds fewer bases, and a lower
  highest factor for a damaged tank holds more.
- **Two risk profiles.** Alone, the faster profile costs deaths: the factor
  of at most 2 gave 10 deaths against 5 in 8 games of 10 minutes on Everard
  Island, and 3 runs broke their limits of deaths. Without opponents, time
  counts less, so the brain takes the faster profile only when a player
  who is not an ally is in the game. The retreat at 10 armour alone made no
  clear difference: 59 deaths against 57 over all the sets without
  opponents.
- **Alone against duels.** A change must not lose in duels, because a real
  game has opponents. The explorer that goes where the most unknown map is
  near made Everard Island 21% faster alone and made no clear difference in
  duels, so it is in the brain.

### Rejected changes

Each line is 256 duels on the same seeds against the robot with boats and
repairs. The first group changes the robot before the retreat change, whose
own result is +0.16 ± 0.19 bases per game and 557 deaths. The second group
changes the robot with the retreat at 10 armour, whose own result is
+0.39 ± 0.18 and 619 deaths.

| Change | Bases held, difference per game | Deaths |
|---|---|---|
| Stop to top up on a friendly base on the way | +0.06 | 577 |
| Turn to dodge shells from behind | −0.06 | 545 |
| Danger weight 1 for paths, not 2 | +0.24 | 627 |
| Danger weight 1.5 | +0.20 | 606 |
| Danger weight 4 | −0.21 | 553 |
| Danger weight 6 | −0.33 | 491 |
| Explore for unseen bases only | +0.16 | 551 |
| Leave a base at 30 armour and shells, not 38 | +0.04 | 600 |
| Retreat at 20 armour | −0.43 | 588 |
| Retreat at 15 armour in pillbox range, else 10 | +0.15 | 617 |
| Retreat at 5 armour | +0.51 | 613 |
| With retreat at 10: fight from 15 or 25 armour, not 20 | +0.37, +0.39 | 615, 630 |
| With retreat at 10: start fights at 8 tiles, not 6.5 | +0.37 | 613 |
| With retreat at 10: a covering pillbox costs 20 or 80 tiles, not 40 | +0.41, +0.38 | 623, 619 |
| With retreat at 10: attack a base down to 1 shell, not 5 | +0.40 | 555 |
| With retreat at 10: start sorties at 25 armour, not 35 | +0.38 | 617 |
| With retreat at 10: choose the target base by path cost | +0.20 | 585 |
| With retreat at 10: a damaged tank fears pillboxes at most 4 times as much | +0.47 | 626 |
| With retreat at 10: a damaged tank fears pillboxes as much as an undamaged one | +0.58 | 705 |

With the faster profile, whose own results are +0.64 ± 0.18 on seeds 101
to 228 and +0.83 ± 0.18 on seeds 229 to 356:

| Change | Bases held, difference per game | Deaths |
|---|---|---|
| Danger weight 1 for paths, not 2 | +0.47, +0.66 | 669, 729 |
| Retreat at 5 armour, not 10 | +0.73, +0.92 | 692, 717 |

The turns to dodge shells removed some tank hits during retreats, but more
pillbox hits came instead. The retreat at 5 armour is not clearly better
than at 10 in both tests, it dies more, and one more hit kills the tank. Earlier rejected changes: base
order with a look at the next base, a cover rule for pillbox approaches,
attacks on pillboxes that guard bases, the danger of enemy tanks in paths,
fighting on to 5 armour, other sizes of exploration chunks, and a stricter
rule for explored chunks.

## Open problems

- **Retreats.** A robot spends about 36% of a duel on the way to a base and
  on it, 13% of the duel to get shells with armour left.
- **Tank fights.** In duels between equal robots, most deaths come from
  the enemy tank during a retreat. A tank cannot see the armour of the
  enemy, so it cannot tell when to fight on. The fight settings make no
  clear difference.
- **Open sea.** The brain ranks open sea low when it explores. An island
  far out of view takes minutes to find.
- **Builder.** The builder does not build roads or lay mines. No test
  damages a friendly pillbox yet, so its repairs are not tested.
- **Older fields.** `tankdirection` and `Tank.direction` round down, and
  `Tank.friendly` is one-sided. Version 3 keeps them for version 2 robots.

## Next steps

1. Cut the time of retreats, for example with a better choice of the base
   to refuel on.
2. Defend bases and pillboxes: come back to a base that an enemy attacks,
   and test the repairs.
3. Use the builder for roads and bridges on routes that the tank uses often.
4. Consider a learned part for tank fights, trained in duels in the
   simulator.
