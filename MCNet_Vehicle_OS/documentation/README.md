# MCNet Vehicle OS: overview

Three programs share one encrypted radio link:

- **Vehicle OS** runs on the tank. It drives, navigates, manages fuel and stops when something is wrong.
- **Headquarters** runs on an Advanced Computer at your base, with an optional Advanced Monitor.
- **Scout** runs on a turtle that surveys ground for the map (optional).

![Drive page](images/hq_drive.png)
![Map page](images/hq_map.png)

## Guides

1. [Materials](MATERIAL_REQUIREMENTS.md)
2. [Hardware setup](HARDWARE_SETUP.md)
3. [Installation](INSTALLATION.md)
4. [Private GPS and automatic calibration](PRIVATE_GPS.md)
5. [Troubleshooting](TROUBLESHOOTING.md)
6. [Peripheral API reference](PERIPHERAL_API_REFERENCE.md)
7. [Test report](TEST_REPORT.md)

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
- Equipment starts safe. It works only when an operator arms it, and it disarms on automatic driving, link loss and emergency stop. The Player Detector is used only to wait for people standing in the way. It is not connected to the equipment.

## Radio security

Every vehicle has its own 20-character pairing code. Messages are encrypted and signed with it, and old or repeated messages are rejected. Anyone who knows the code can drive the vehicle, so lock the room your headquarters computer is in. If a code leaks, make a new one: run `vehicle_calibration`, step 8.

## Files on the computer

Programs are in `/mcnet`, settings, maps and logs in `/mcnet/data`. Reinstalling keeps the data.
