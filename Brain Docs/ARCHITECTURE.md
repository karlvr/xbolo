# XBolo Brain Architecture

## Overview

A brain is a robot: a `.xbolorobot` bundle whose principal class conforms to
`GSRobotProtocol`. [INTERFACE.md](INTERFACE.md) specifies the interface: the
fields that a robot gets and sets, the conventions for positions and angles,
and the facts about the game that a robot needs.

The Standard Autopilot bundle holds the brains of this project. Its principal
class is `BaseCollectorBrain`. `StandardAutopilot.swift` is the original
sample robot, and the bundle does not use it.

## Layers

The brain has two layers:

- **Foundation** holds parts that any brain can use. They do not decide what
  to do. They find out about the world and carry out a decision.
- **Brains** hold the decisions. A brain is a state machine on top of the
  foundation parts.

### Foundation

| File | Purpose |
|---|---|
| `GameConstants.swift` | Values from the engine, such as speeds, acceleration and stopping distance, and the conversions of angles and headings. |
| `WorldModel.swift` | The map as the player knows it: terrain classes, bases, pillboxes, the danger from hostile pillboxes, and the nearest safe tiles and bases. |
| `Navigation.swift` | A* path search over the map, with costs for terrain and danger. |
| `Steering.swift` | Turns a target or a path into accelerate, brake and turn keys. It follows a path by pure pursuit and brakes for corners and arrivals. |
| `ShellDodger.swift` | Changes the speed of the tank so that approaching shells miss. |
| `Aiming.swift` | Chooses the gun range and the fire key for a target. |
| `ProgressTracker.swift` | Finds a stuck tank from its position, the tick and `tankobstructed`. |

### Base Collector brain

`BaseCollectorBrain` captures bases. Its states are:

| State | Behaviour |
|---|---|
| `scanning` | Choose a target base. The cost of a base is its distance plus a cost for each hostile pillbox that covers it. |
| `navigatingToBase` | Follow the path to the target base. |
| `attackingBase` | Shoot a hostile base until the brain can capture it. |
| `retreatingToRefuel` | Go to the nearest safe friendly base when armour or shells are low. |
| `refueling` | Stay on a friendly base until the stocks are full. |
| `exploring` | Go to the nearest area that the player has not seen, when the brain knows no target. |
| `escaping` | Leave the range of hostile pillboxes when the brain has nothing to do. |

When the brain has nothing to do, it parks: it refuels on a safe base, or it
leaves the range of hostile pillboxes, or it brakes.

## Simulator

The simulator (`Simulator/`) runs the game engine and one robot without the
app. It runs faster than real time and gives the same result for the same
seed. It writes a trace, events, a summary and a picture of each run. The
scenarios in `Simulator/Scenarios` and `Simulator/Islands` test a robot, and
`run-scenarios.py` compares the results with an earlier run.
[Simulator/README.md](../Simulator/README.md) describes how to use it.

Use the simulator for each change to a brain. A change that makes one
scenario better can make another worse, and only a full run shows that.
