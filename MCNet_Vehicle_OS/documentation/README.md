# MCNet Vehicle OS: overview

Three programs share one encrypted radio link:

- **Vehicle OS** runs on the tank. It drives, navigates, manages fuel and stops when something is wrong.
- **Headquarters** runs on an Advanced Computer at your base, with an optional Advanced Monitor.
- **Scout** runs on a turtle that surveys ground for the map (optional).

![Drive page](images/hq_drive.png)
![Map page](images/hq_map.png)

The **Map** key shows heights relative to the selected vehicle’s estimated ground level (Y). Without a vehicle fix, HQ uses surveyed ground at the map center or Y=63. Green is within two blocks of that level, dark green is lower, brown is 3–10 blocks higher and sand is 11 or more blocks higher. Blue marks water, gray marks obstacles, purple marks drops and black is unsurveyed. At close zoom, thin lines mark crossings of four-block elevation bands. Tight spacing suggests a steep slope. Colors show elevation, not a guarantee that the tank can cross.

## Guides

1. [Materials](MATERIAL_REQUIREMENTS.md)
2. [Hardware setup](HARDWARE_SETUP.md)
3. [Installation](INSTALLATION.md)
4. [Troubleshooting](TROUBLESHOOTING.md)
5. [Peripheral API reference](PERIPHERAL_API_REFERENCE.md)
6. [Test report](TEST_REPORT.md)

## Headquarters pages

| Page | Use |
|---|---|
| Fleet | Add and select vehicles, stop all |
| Map | Terrain, vehicles and route. Click to add waypoints |
| Drive | Manual control. W S drive, A D steer, Q E turn on the spot, Space is emergency stop |
| Missions | Waypoints, saved routes, patrol, return home, pause and resume |
| Equip | Arm, aim, fire, assemble, ammunition count |
| Fuel | Level, use, runtime and range |
| Diag | Alarms, wheels, sensors, recent log |
| Setup | Speed, clearance and other limits, rename, maintenance |

Keyboard driving needs the computer screen. On a monitor, use the on-screen buttons.

## How it behaves

- It always starts **parked with the brakes on** and never resumes a mission by itself.
- Manual driving stops 0.75 s after the last control message.
- It pauses when the headquarters link is silent for 5 s, when the position is lost for 2 s, and when no route is found.
- It makes an emergency stop when a wheel, a direction relay or the Navigation Table disconnects. That stays locked until someone clears it.
- Below the fuel reserve it drives home, if a home is set. Otherwise it pauses.
- Equipment starts safe. It works only when an operator arms it, and it disarms on automatic driving, link loss and emergency stop. The Player Detector still checks for people in the way during automatic driving.

### Braking and obstacle recovery

Use **Brake** in the HQ header while moving, **B** on the Drive page or tank keyboard, or **Missions → Pause**. Resume a saved mission with **Missions → Resume**, or take manual control. Space and E-STOP still cancel the mission and require Clear.

When the tank stalls under forward power, it brakes, backs up and plans around the suspected contact. For 60 seconds the planner avoids a four-block radius near the nose. This estimate stays off the permanent terrain map. A rear sensor can stop reversing if blocked or unavailable. Fit one for rear coverage. Repeated failures pause the mission. A lost front or down sensor during route following also pauses it.

### Hull damage

Connect a Geo Scanner and Physics Assembler. Park the assembled, intact tank until the event log shows **Hull reference saved**. The computer saves two matching scans as a reference in `/mcnet/data/hull.dat`. After a rebuild or scanner move, stop the program, remove that reference and its `.bak` copy if present, then restart while parked.

Every three seconds, the tank checks which reference positions are empty on two consecutive scans. The percentage covers only the scanner's eight-block radius. Any loss raises an alarm, 5% limits autonomous driving to crawl speed and 20% pauses movement until repaired. Resume manually after the alarm clears. Empty or unavailable scans raise a scanner warning. Blocks outside the scan, internal component faults and replacements at occupied positions cannot be identified by this check.

### Auto aim

Update both HQ and Vehicle OS. With a Player Detector attached and the cannon assembled, open Equip, arm the mount, choose Auto aim and watch the name at HQ. The tank selects the nearest detected player 10–128 blocks from its reference point, excluding known dimension mismatches. It keeps that player until lost, then searches again. Searching disables FIRE. Firing is manual and the vehicle rejects a shot if the displayed name has changed.

Auto aim excludes **StarTraveler24** and **CYTXunlimited** regardless of capitalization. Add other allies as lowercase entries such as `alex = true` inside `aimIgnore` in the vehicle's `/mcnet/data/config.dat` and restart. The detector cannot identify teams. Exclusions prevent selection only. Check for players in the line of fire and blast area before firing manually.

Stop aim, manual angle changes, assembly changes, lost vehicle position and disarming cancel tracking. Stopping leaves the last commanded angles in place.

Tracking uses the vehicle reference point as the pivot, local yaw zero toward +Z and positive pitch upward. Check these conventions on your mount. A displaced mount can introduce error at close range. Tracking does not compensate for projectile drop, movement or obstacles.

## Radio security

Every vehicle has its own 20-character pairing code. Messages are encrypted and signed with it, and old or repeated messages are rejected. Anyone who knows the code can drive the vehicle, so lock the room your headquarters computer is in. If a code leaks, make a new one: run `vehicle_calibration`, step 8.

## Files on the computer

Programs are in `/mcnet`, settings, maps and logs in `/mcnet/data`. Reinstalling keeps the data.
