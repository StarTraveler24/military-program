# Mountain tank v2: hardware specification for the software side

For whoever works on navigation and mountain driving (Codex, `feature/player-auto-aim`). This branch changes no software.

**Status: calculated and simulated, not driven in the game yet.** Numbers marked *calc* come from the mod formulas and block positions. Numbers marked *sim* come from `tools/schematic/mountain_sim.py`. Measure the real tank before relying on a limit.

## What changes for the software

1. **Run the whole setup again.** Table height, top speed and sensor positions are all different.
2. **Wheel mounts, relays, gearshifts, computer, scanners, modem and cannon have not moved.** Wheel detection and relay mapping work as before.
3. **The wheels are no longer where the mount blocks say.** `hardware.layout` uses the mount positions, so the steering angles are slightly off (table below).
4. **The tank pulls 7 times harder than the original and brakes about 5 times shorter.** Small throttle steps matter more.

## Position and size

Offsets are from the vehicle reference point, the centre of the six wheel **mounts** (x = 11.17, z = 5.5 in schematic coordinates). Forward is -x, right is -z. Heights are above level ground, parked.

| | Original | v2 |
|---|---|---|
| Length, hull with sensors / with barrel | 12 / 15 | 13 / 15 |
| Width | 9 | 9 hull, **8.9 over the tires** |
| Height of the highest block | 6.2 | **7.4** |
| Ground clearance | 0.16 | **1.37** |
| Centre of gravity: height | 2.5 | **3.9** |
| Centre of gravity: forward of the reference point | 0.3 | 0.55 |

## Wheels

| Axle | Mount block x | Mount f (what the software sees) | Real wheel f | Real wheel r |
|---|---|---|---|---|
| Front | 7 | +3.67 | **+4.17** | ±4.0 |
| Middle | 11 | -0.33 | **+0.17** | ±4.0 |
| Rear | 14 | -3.33 | **-3.83** | ±4.0 |

Mount r is ±2.0. Using the real values in `driving.steering` would reduce tire scrub. It is optional: every *sim* figure here uses the current formula.

- Wheel centre height 2.50, tire radius 2.0, suspension travel 0.65.
- The wheel rays reach 1 block ahead of and behind each wheel centre. The front of the tire is at f = 6.17, but the ground is first felt at f = 5.17.
- Tires have no collision in the mod. They pass through walls and trees. The hull does not.

## Navigation Table and sensors

These are now part of the schematic and wired in. Each new modem still has to be right-clicked until it turns red.

| Part | Block | f | r (right +) | Height | From the table: f / r / u |
|---|---|---|---|---|---|
| Navigation Table | (13, 3, 4) | -2.33 | +1.0 | **4.88** = `tableHeight` | 0 / 0 / 0 |
| Front sensor, centre | (6, 0, 5) | +4.67 | 0 | 1.88 | +7 / -1 / -3 |
| Front sensor, right | (6, 0, 3) | +4.67 | +2.0 | 1.88 | +7 / +1 / -3 |
| Front sensor, left | (6, 0, 7) | +4.67 | -2.0 | 1.88 | +7 / -3 / -3 |
| Down sensor, right | (4, 2, 3) | +6.67 | +2.0 | 3.88 | +9 / +1 / -1 |
| Down sensor, left | (4, 2, 7) | +6.67 | -2.0 | 3.88 | +9 / -3 / -1 |

- The last column is what setup asks for ("blocks from the Navigation Table").
- Let setup measure `base` for the down sensors. The sensor centre is 3.88 above ground.
- `noseGap` for the front sensors: 2 to the down sensors, 4 to the barrel tip.
- On level ground the front sensors see walls 2 blocks or taller. **Nose-up by about 2° or more, they look over a 2-block wall**, which the down sensors then catch as "step too high".
- Nothing watches the strip between r = 2 and the wheels at r = 4. Keep the existing ±4 widening of hazards.
- Put a filled water bucket in each down sensor's filter slot.

## Limits

| | Recommended for automatic driving | Where it fails |
|---|---|---|
| Nose up, sustained | **27°** (1 up per 2 along) | *sim*: 35° hill climbed, 40° not |
| Nose up, for up to 3 blocks of height | 45° (1 up per 1 along) | *sim*: 4 blocks of height gets stuck at the top edge |
| Nose down | 27° | *sim*: 45° driven without tipping |
| Roll | **25°** | *sim*: 45° side slope driven at 3 blocks/s without tipping |
| Support lost | never above 45° | *calc*: **60°** in any direction, because the mod ignores ground tilted further than that |
| Step up | 1 (2 if needed) | *sim*: 2 climbed from every start position tried, 3 not |
| Drop | 2 | *sim*: 4 blocks survived, with a 33° nose dive |
| Ditch | 3 wide | *sim*: 4 wide crossed |

**Tilt alarm:** on rough hills, short swings reach 37° pitch and 22° roll (95th percentile of the peaks, *sim*). `maxTilt = 28` on a single reading would stop the tank on ground it can climb. Suggestion: trip when tilt stays above 32° for a second, or at once above 45°.

**If it stops at a sharp top edge:** front wheels hang free and the steps hold the others. Back down 4 blocks and take the edge at an angle, or where it is less steep. More throttle does not help.

## Speed and brakes

| | Original | v2 |
|---|---|---|
| Top speed, *calc* | 7.5 blocks/s | 11.3 blocks/s |
| Stopping distance from 4 blocks/s, *sim* | 2.2 | 0.4 |
| Stopping distance from top speed, *sim* | 3.8 | 1.1 |
| Turning on the spot, full power, *sim* | 20°/s | 34°/s |
| Turning radius at 2 / 4 blocks/s, *sim* | 9.6 / 9.5 | 10.8 / 12.0 |
| Turning radius the software calculates | 6.35 | 6.35 |

- Full brake holds the parked tank on a 45° hill (*sim*, under 0.5 blocks of settling).
- The real turning circle is wider than the software's figure, on the original too. Use turning on the spot for anything under 12 blocks.
- Stopping distances exclude the delay of the computer, sensors and server. `decel = 2.5` stays a safe planning value.

## Suggested driving values

| Setting | Value | Why |
|---|---|---|
| `tableHeight` | 4.88 | Setup measures it |
| `topSpeed` | 11.3, then whatever setup measures | |
| Speed on level ground | 4 | Same as now |
| Speed on hills and rough ground | **3** | Speed used for most tests |
| Speed over a 2-block step or a top edge | 2 | |
| `maxStep` | 1 | 2 works in the simulation, test it first |
| `maxDrop` | 1.6 | Keep until drops are tested |
| `clearance` | 6.5 | Still fits; the tires reach 4.44 to each side |
| Slopes | Straight up or down where possible | |

## Engine and fuel

Engine 128 RPM. Six wheels use 12,288 of 196,608 SU (6%). Diesel use is 0.1 mB per tick, the same as at 64 RPM, because it depends on load and not on speed. A full engine tank of 4,000 mB lasts about 33 minutes, plus whatever the fuel tank feeds in.
