# Troubleshooting

Start with the message on the tank's screen or the **Diag** page. For a full report, hold Ctrl+T on the tank and type `vehicle_diagnostics`. It drives nothing and saves `/mcnet/data/report.txt`. Events are in `/mcnet/data/events.log`.

## Messages

| Message | What to do |
|---|---|
| no Navigation Table connected | Right-click its wired modem until it is red, then run setup step 1 |
| compass is not bound to a lodestone | Use the compass on the lodestone again and put it back in the table |
| no GPS fix: need 4 GPS hosts, heard 2 | Some hosts are unloaded or off. Look at a host's screen |
| no GPS fix: no hosts heard | The GPS code on the tank and the hosts differs, or all hosts are off |
| no GPS fix: GPS hosts disagree | A host has wrong coordinates. It shows in red on the hosts |
| GPS host has wrong coordinates | Press S on that host and correct them |
| lodestone and GPS are blocks apart | The lodestone was moved, or a host is wrong. Run [automatic calibration](PRIVATE_GPS.md) |
| position jumped | The lodestone was broken or moved, or the server lagged. Check the lodestone |
| wheel has no direction relay | Run setup step 3 with the engine on |
| wheel turning the wrong way | A relay or gearshift was changed. Run setup step 3 |
| engine is not turning the wheels | Check fuel, and that no redstone signal reaches the engine |
| drivetrain overstressed | Slow the engine down or remove load. The six wheel mounts need stress capacity |
| no route: blocked or not surveyed | Move the waypoint, survey the area with a scout, or add the down sensors |
| no way through found | It searched for 3 minutes without getting closer. Add waypoints around the obstacle |
| wrong fuel | The medium engine runs on diesel, fuel oil or petroleum. It never mixes fuels |
| no feed hopper connected | Turn on the modem on the hopper above the cannon mount |
| no rounds in the chests | Add Autocannon Cartridges or Machine Gun Rounds, and turn on the chest modems |
| emergency stop is active | Fix the cause, then choose Clear at headquarters or press X on the tank |

## Headquarters shows OFFLINE

- Both computers need an **Ender** Modem. An ordinary wireless modem has a short range.
- The pairing code must match. Press C on the tank to see it.
- The headquarters chunk and the tank must be loaded.

## It drives the wrong way or steers backward

Run setup steps 2 to 4 again, then step 7.

## Position is off by a few blocks

With private GPS, run [automatic calibration](PRIVATE_GPS.md). Otherwise correct the Navigation Table offsets in setup step 5. If the error changes as the tank turns, the offsets are wrong. If it stays the same, the lodestone coordinates are wrong.

## Turning on the spot does not work

The tank notices after about 4 seconds and uses wide turns. You can also switch off **Turn on the spot** under Setup.

## Does the Chunky Turtle keep the tank running?

This needs one test in the game:

1. Send the tank on a long patrol and stay more than your view distance away for 10 minutes.
2. Watch it at headquarters, or have someone near the base watch.
3. Open `/mcnet/data/events.log` on the tank.
   - No "control loop stalled" or "booted; was off for" lines: it stayed loaded.
   - "booted; was off for 300 s": it unloaded. A player must stay near it, or it needs another chunk loader.

An unloaded tank comes back parked.

## Why does the mounted Geo Scanner show no terrain?

An assembled vehicle's blocks are stored in a separate area of the world, and this scanner reads the blocks around it *there*. It sees only the tank. The software therefore maps terrain with Optical Sensors and the scout turtle. `vehicle_diagnostics` checks this and tells you if your server behaves differently.
