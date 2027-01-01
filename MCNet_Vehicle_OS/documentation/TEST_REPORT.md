# Test report

Date: 31 December 2026. Version 1.2.0.

**Setup, position and manual driving have been confirmed in the game by the owner.** Everything else is simulated or read from source. The labels below say how each claim is known.

| Label | Meaning |
|---|---|
| Simulated | Ran in the test suite: real CC:Tweaked BIOS and programs, simplified physics |
| From source | Read from the mod files in the pack |
| Reported in game | Observed by the owner |
| Untested | Needs a test in the game |

## Simulated: 42 of 42 pass

| Test | Result |
|---|---|
| Crypto matches reference | Pass |
| Boots parked with brakes on | Pass |
| Position is exact at any heading and slope | Pass |
| Manual drive and deadman | Pass |
| Emergency stop preempts and locks | Pass |
| Drives to waypoints and parks | Pass |
| Routes around a wall it cannot see beforehand | Pass |
| Falls back to wide turns when pivoting fails | Pass |
| One front sensor still gets around a wall | Pass |
| Stops before a cliff and water | Pass |
| Refuses unsurveyed ground without sensors | Pass |
| One down sensor is not enough for unsurveyed ground | Pass |
| Patrol loops until paused and resumes | Pass |
| Link loss stops mission and never auto resumes | Pass |
| Survives heavy packet loss | Pass |
| Forged and replayed messages are ignored | Pass |
| Reboot mid drive comes back parked | Pass |
| Terminate applies brakes | Pass |
| Losing a wheel relay or table stops | Pass |
| Low fuel returns home and wrong fuel is not mixed | Pass |
| Refuels and learns consumption | Pass |
| Equipment needs arming and disarms itself | Pass |
| Hopper is kept filled with usable rounds only | Pass |
| No hopper means no reload and no errors | Pass |
| Armed equipment goes safe on link loss | Pass |
| Waits for a player in the way | Pass |
| Gps backup works from wired modem | Pass |
| Private GPS host sets up and checks neighbours | Pass |
| Private GPS gives position and vehicle stays silent | Pass |
| Private GPS ignores forged, replayed and public hosts | Pass |
| Private GPS leaves out one wrong host | Pass |
| Auto calibration measures everything | Pass |
| Auto calibration corrects wrong settings | Pass |
| Auto calibration without lodestone or pivot | Pass |
| Auto calibration stops safely and saves nothing | Pass |
| Ordinary compass is rejected | Pass |
| Two vehicles one headquarters | Pass |
| Calibration finds mixed wiring without moving | Pass |
| Installers work online and offline | Pass |
| Diagnostics program runs | Pass |
| Interface fits other screen sizes | Pass |
| Scout survey reaches vehicle map | Pass |

The simulated tank has invented acceleration, grip and turning. These tests show that the logic is right. They do not show how the real tank handles.

## Schematic

| Check | Result |
|---|---|
| File reads and writes back without loss | Pass |
| Block count before and after | 318 and 318 |
| SecurityCraft blocks left | 0 (119 replaced) |
| Positions, functional blocks, wiring and shafts unchanged | Pass, compared block by block |
| Older hardened steel recoloured for the camo | 83 |
| Loads in the Schematicannon and assembles | Untested |
| Weight unchanged | Expected: no weight setting was found for either block. Untested |

## Reported in game

- Setup step 3 matched all six wheels to their relays.
- Lodestone position matched F3 within about a block. Heading was right.
- Headquarters link, engine refuelling and manual driving work.
- Wheel steering and brakes, relays reversing single wheels, and the wheel to relay pairs.
- Cannon mount computer control, which can drop out when the shaft speed changes.
- Ender Modem messages, fuel transfer, 98,304 SU capacity and 0.1 mB per tick fuel use.

## From source

- The point a wireless modem measures from (CC:Tweaked 1.120.2).
- Every method in the [API reference](PERIPHERAL_API_REFERENCE.md).
- Position from a lodestone compass, heading from the Navigation Table, GPS distances on a vehicle.
- The mounted Geo Scanner and the Chunky Turtle act on the storage area, not the world.
- Recipes, read from the client's copy of the scripts.

## Untested: check these in order

| # | Check | How |
|---|---|---|
| 1 | Recipes on the server | Look up hardened steel, Navigation Table and Optical Sensor in JEI |
| 2 | Schematic prints and assembles | Schematicannon in a safe place |
| 3 | Peripherals answer | `vehicle_diagnostics`, every line PASS |
| 4 | Relays and steering | Setup steps 3 and 4 |
| 5 | Position | Setup step 5, compare with F3, then turn the tank and compare again |
| 6 | Brakes hold on a slope | Park on a slope and wait |
| 7 | Speed and stopping distance | Setup step 7 |
| 8 | Emergency stop | From headquarters at low speed |
| 9 | Turning on the spot | Q and E on the Drive page |
| 10 | Edge and water sensing | Drive slowly toward a 3-block drop with a hand on Space |
| 11 | Aim, fire and automatic reload | Equip page, with the barrel pointing somewhere safe |
| 12 | Private GPS distances on the moving tank | Position with the GPS alone, compare with F3 at two headings |
| 13 | Automatic calibration | Run it on level ground and compare the table and modem with the real tank |
| 14 | Staying loaded far away | [Chunky Turtle test](TROUBLESHOOTING.md#does-the-chunky-turtle-keep-the-tank-running) |
