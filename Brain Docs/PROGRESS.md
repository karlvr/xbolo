# Robot progress report

This report covers the work on the robot brain on the branch
`claude/brain-on-develop`, from the simulator to pillbox attacks.

## Summary

- **Simulator.** `xbolo-sim` plays a robot on a map, alone or against
  opponent robots, more than 100 times faster than real time, and gives the
  same game for the same seed. 18 scenarios, 24 random islands and a
  scenario runner test each change. See
  [Simulator/README.md](../Simulator/README.md).
- **Interface version 3.** A robot gets what a player sees, as exact numbers:
  the exact angle, speed and heading of the tank, the gun, the builder, the
  lists of pillboxes, bases and players, chat, and the tick. It can send chat
  messages and leave alliances. Version 2 robots work without changes. See
  [INTERFACE.md](INTERFACE.md).
- **Brain.** The robot now captures every base on Everard Island and on 48
  random islands, attacks and captures pillboxes, puts them down to defend
  its bases, shoots through walls on its way, fights enemy tanks, takes a
  boat to other islands, and keeps out of danger much better.

| Test | Original brain | Now |
|---|---|---|
| Small scenarios | 0 of 12 pass | 14 of 14 pass (2 of them new) |
| Everard Island, 10 minutes, 8 seeds | 2 bases in 3 seeds, 5 deaths | 88 of 88 bases, 12 pillboxes, 8 deaths |
| Everard Island, 30 minutes, 8 seeds | — | 88 of 88 bases, 38 pillboxes, 15 deaths |
| 12 tuning islands, 5 minutes | 44 bases, 97 deaths | 78 of 78 bases, 15 pillboxes, 2 deaths |
| 24 new islands, 5 minutes, not tuned | — | 141 of 141 bases, 29 of 91 pillboxes, 10 deaths |

The robot captures all 11 bases of Everard Island in a median of 5.1
minutes.

Duels on Everard Island, 16 games of 10 minutes:

| Robot | Opponent | Deaths | Opponent deaths | Bases held at the end |
|---|---|---|---|---|
| Before fights | Before fights | 14 | 14 | 66 against 81 |
| With fights | Before fights | 4 | 50 | 71 against 87 |
| With fights and boats | With fights | 28 | 26 | 69 against 97 |

The second robot of a duel holds more bases in every pair, also when both
robots are the same, so compare each row with the row of the same pair.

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
  lost armour.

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
- **Boats.** Paths can lead back to a boat and across the sea, and landings
  go through rivers to keep the boat.
- **Exploration.** The brain explores only while bases or pillboxes are
  unseen.
- **Safety.** No attacks on pillboxes near spawn points, a careful approach
  to bases on the coast, and no refuelling on an empty base.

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
- **The simulator records hidden values.** The fire interval of a pillbox is
  in the events only to test the robot's estimates. The robot does not get
  it.

## Open problems

- **Deaths in pillbox fights.** Most deaths now come on the way out of a
  fight, when the only way back passes other pillboxes.
- **Tank fights.** In duels between equal robots, most deaths come from
  the enemy tank during a retreat. A tank cannot see the armour of the
  enemy, so it cannot tell when to fight on. Fighting on to 5 armour was
  worse.
- **Exploration.** On Everard Island, exploration still takes about a
  quarter of the time to the last base capture.
- **Repairs and mines.** The builder does not repair pillboxes, build roads
  or boats, or lay mines.
- **Older fields.** `tankdirection` and `Tank.direction` round down, and
  `Tank.friendly` is one-sided. Version 3 keeps them for version 2 robots.

## Next steps

1. Defend bases and pillboxes: repair friendly pillboxes, and come back to a
   base that an enemy attacks.
2. Improve tank fights: dodge across the enemy's line of fire, and choose
   when to fight from the damage done.
3. Use the builder for roads and bridges on routes that the tank uses often,
   and to build a boat on a river when the tank needs one.
4. Consider a learned part for tank fights, trained in duels in the
   simulator.
