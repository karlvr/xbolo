# Matching Mac Bolo's rules

XBolo aims to play as Mac Bolo 0.99.7, Stuart Cheshire's original game.
Mac Bolo is closed source, so this document records the evidence for each
rule, what xbolo changed to match it, and what is still open.

## Sources

The sources are listed from the strongest to the weakest:

1. **Stuart Cheshire's own text.** His `Brain.h` for Mac Bolo robots, his
   manual and his FAQ. A copy of `Brain.h` is in the docs of the replay
   parser below.
2. **Measurements of Mac Bolo replay logs.** The
   [Ancient Bolo Parser](https://github.com/rooklift/ancient_bolo_parser)
   reads the log files of Mac Bolo 0.99.7 and measures the rules over 443
   to 1,030 real games: see its `docs/GAMEPLAY.md`, `docs/FORMAT.md` and
   `docs/FORMAT.notes.md`. It builds on the log format that Carl Osterwald
   (“wharf rat”) found for his BoloViewer around 2001 to 2003. The logs do
   not record base armour, so the parser reconstructs it from a model, and
   those numbers are not independent.
3. **Players' guides.** The
   [Bolo guides collection](https://dialup.party/~jolo/bolo/guides/), for
   example the rec.games.bolo FAQ and Puppy Love's tactics guide.
4. **WinBolo.** The [WinBolo fork](https://github.com/john-winbolo/winbolo)
   is a reimplementation. Its table of “classic” rules holds John
   Morrison's WinBolo 1.x values, not Mac Bolo's. Its opt-in Mac Bolo rules
   cite replays and a disassembly.

In the tables, “squares” and “tiles” are the same unit: a map square is 16
pixels. The game runs at 50 ticks a second. Mac Bolo counts a tank's armour
in 9 units, and xbolo in 40 points; one Mac Bolo unit is 5 xbolo points, and
in both games the 9th hit kills a tank.

## Rules that xbolo changed to match Mac Bolo

All of these changed on `develop` in November 2026, one commit each. They
change normal play.

| Rule | xbolo before | Mac Bolo, now in xbolo | Evidence |
|---|---|---|---|
| Pillboxes that a hit on a base angers | the owner's and allies' pillboxes within 8 squares | live pillboxes of the owner and allies whose square is strictly within 7 squares of the base's square, centre to centre | replay logs: 190,995 base hits |
| Armour at which a hostile base stops a tank | 5 or more | 10 or more; a tank drives onto it and captures it at 9 or less. Shells still hit it at 5 or more. A builder follows the tank's rule. | `Brain.h` (`BASE_RESIST_TANKS` 10, `BASE_RESIST_SHELLS` 5); replay logs; the FAQ's “17 shots”. The builder rule is inferred, not measured. |
| Base refill | 1 unit each 600/n ticks for n players; a hit restarted the count | 1 unit each 1000/n ticks; hits do not restart it | replay logs; Puppy Love's “one unit per player every twenty seconds” |
| Forest hiding from pillboxes | smooth visibility, and visible within 2 squares | hidden when every square within 9 pixels of the tank's centre, on each axis, is forest; no exception near a pillbox | Stuart's manual (“completely enclosed in forest”); replay logs: 319,754 of 320,198 cases |
| Shell speed | 7 squares a second | 6.25 squares a second (2 pixels a tick), for tank and pillbox shells | replay logs |
| Start and reach of a pillbox shell | starts 0.71 squares out | starts 0.5 squares out in the direction of its flight, passes through its own pillbox's square, and lands 8.5 squares out | replay logs (the start is inside the pillbox's square at most angles) |
| Pillbox target range | 8 squares | 8.5 squares, as far as its shells fly | replay logs: 102,929 contested shots |
| Pillbox shells in flight | no limit | no pillbox fires at a tank while 12 pillbox shells fly at it | replay logs: 979 of 1,030 games reach the limit |
| Explosion and respawn after a death | explosion after 45 ticks, new tank after 150 (3 seconds); a mine kill exploded at once | explosion after 49 ticks, new tank after 300 (6 seconds); a mine kill follows the same times | replay logs: crater 48 to 50 ticks, new tank 302 to 308 ticks on one machine |
| Refuel on a base | 5 armour each 46 ticks, a shell or a mine each 7 | 5 armour each 50 ticks, a shell or a mine each 8 | replay logs on one machine |
| Superboom | 32 or more mines | more than 60 shells and mines together; a superboom also takes 4 armour from each pillbox in its four squares | replay logs: 14,365 deaths |
| Mine damage | 10 armour | 15 armour, or 10 when 15 would kill | replay logs: 7,348 explosions |
| Mine chain | 6 ticks from square to square | 8 ticks | one emulator log |
| Turning on crater, rubble, swamp and river | 1/16 of a circle in about 31 ticks | about 26 ticks (0.75 radians a second) | replay logs: 24 to 28 ticks |
| Knockback from a shell | about 7 pixels in 14 ticks, whatever the armour | 8 pixels at full armour and one pixel more for each lost unit, fading over about 44 ticks | replay logs |
| Builder in forest | half of its road speed | 0.46 of its road speed | replay logs |
| Parachute of a new builder | 0.59 squares a second | 0.375 squares a second (0.12 pixels a tick) | replay logs |

Three fixes came with these changes:

- After a base hit, the server limited the fire interval of the wrong
  pillbox. It now limits the pillbox that it heated.
- The server now keeps the owners of pillboxes and bases from a map, as
  speciality maps expect. An owner that is not a player slot, 0 to 15, is
  neutral. A pillbox or a base whose slot has no player is hostile to every
  tank until a player joins that slot, and base control does not count for
  an empty slot.
- The server built a pillbox on a damaged wall when a client asked for it.
  In Mac Bolo, a wall takes a pillbox only when it is rubble, and xbolo's
  client asks only for swamp, crater, road, rubble and grass. The server now
  refuses a damaged wall too, and gives the trees back. A repair, however,
  now works on any square, because a pillbox fills its square: before, the
  server did not repair a pillbox that a map put on a wall or in a forest.

## Rules where xbolo already matches Mac Bolo

- Pillbox armour: 15, and 1 for each shell.
- A pillbox fires at the nearest hostile tank, leads a moving tank, and
  fires at tanks in boats but not at builders.
- Pillbox heat: each hit halves the fire interval, from 100 ticks down to
  about 6, and the interval grows back about 1.5 ticks each quiet second.
- Neutral pillboxes do not get angry when a player's base near them is shot.
- A shell takes 5 armour from a tank, and the 9th hit kills it.
- A wall takes 5 hits to become rubble, and one hit fells a tree.
- A tank fires a shell each 13 ticks, and a tank shell starts half a square
  in front of the tank.
- A base holds at most 90 armour, shells and mines, and a hit takes 5 armour.
- A captured enemy base has no stocks.
- Tank speeds on each terrain, and turning on road, grass and forest.
- The builder's speed on road, grass and rough ground, and its tree costs.
- A dead pillbox drops with 0 armour and keeps its owner.
- Spawn stocks in open and strict games.

## Rules that are still open

| Rule | What is known | How to settle it |
|---|---|---|
| Armour that a base keeps for itself when it refuels a tank | xbolo keeps 5, WinBolo 10; the logs do not record base armour | the base model of the replay parser, or a run of Mac Bolo in an emulator |
| Tournament spawn shells | a guide says twice the number of unclaimed bases, which xbolo does; WinBolo scales by 16 bases | the replay logs of tournament games on maps without 16 bases |
| Stocks of a neutral base just after capture | xbolo fills it to 90 | the drains in the logs soon after neutral captures |
| A near exception to forest hiding | none in any source | the logs' shots at hidden tanks, sorted by distance |
| Enemy screens and tanks in forest | the parser's owner remembers that a hidden tank is invisible on enemy screens; xbolo draws a smooth fade | a measurement, or the emulator |
| Fastest fire of an angry pillbox | every 5 or 6 ticks; the logs cannot tell them apart | the exact shot ticks from pillbox shell positions |
| Builder work times | Mac Bolo waits 8 to 25 ticks before each job; xbolo waits 21 ticks after each job; the time after a job in Mac Bolo is unknown | the logs, from a job to the builder's return |
| Damage from a chained mine | the parser's owner remembers none | a log of a chain under a tank |
| Tree regrowth | Mac Bolo regrows about 0.76 trees for each grass square next to forest per player-hour; xbolo grows a fixed number per map | a new rule, with the count of such squares |
| River drain without a boat | xbolo drains a shell and a mine each 15 ticks; two Mac Bolo crossings give 18 and 34 | more crossings in the logs |
| Respawn square | Mac Bolo does not always use the nearest or the farthest start | the logs |
| Dead tank's slide | no source | the logs, from a death to the crater |

## How to change a rule

1. Find the strongest evidence for Mac Bolo's rule, in the order of the
   sources above, and record it here with its source.
2. Change one rule in one commit, and give the evidence in the commit
   message.
3. Check robots that depend on the rule. The Standard Autopilot has its own
   copies of several numbers, such as the shell speed and the pillbox range.
