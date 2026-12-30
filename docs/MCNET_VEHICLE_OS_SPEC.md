# MCNet Autonomous Vehicle OS and Hardened Steel Tank
## Create: Warzone — Development Specification for Claude

> **Status:** Development brief only. The vehicle software and modified NBT schematic have not yet been implemented or verified. Claude must inspect the actual modpack and original schematic before producing deliverables.

## 1. Project Objective

Build a complete ComputerCraft vehicle operating system and modify the existing tank NBT schematic for the **Create: Warzone** survival multiplayer Minecraft server.

The vehicle must support remote operation, autonomous navigation, automatic fuel transfer, terrain mapping, chunk loading, equipment diagnostics, and centralized fleet management. It must work without administrator privileges, command computers, creative items, or server configuration changes.

Inspect the supplied modpack, JARs, configurations, recipes, and original NBT file. **Do not invent peripheral APIs, block IDs, recipes, or test results.**

## 2. Known Capability Status

| System | Status |
|---|---|
| Six-wheel steering and independent braking | Confirmed in prior tests |
| Individual gearshift direction relays | Confirmed connected |
| ComputerCraft fluid transfer | Confirmed |
| Remote Ender Modem communication | Confirmed |
| Chunkie Turtle loading | Reported working; verify on moving assembly |
| Standard cannon yaw, pitch, firing | Confirmed |
| Ammunition transfer | Confirmed |
| Player Detector and Geo Scanner connections | Confirmed |
| Reliable vehicle position and heading | Unresolved |
| Autonomous navigation and obstacle avoidance | Not yet implemented |
| Headquarters command interface | Not yet implemented |

Preserve previously working systems. Do not retest established capabilities unnecessarily, but validate them with the actual API before writing integrations.

## 3. System Architecture

Create `vehicle_os.lua` for the onboard Advanced Computer and `vehicle_command.lua` for the headquarters command computer, communicating through Ender Modems.

The system must scale to multiple distinct Aeronautics vehicles. Use configurable vehicle IDs, names, hardware profiles, home positions, and capabilities. Prefer modular code, persistent configuration, automatic discovery, and a first-run setup wizard.

## 4. Hardened Steel Camouflage NBT Conversion

The existing tank schematic uses SecurityCraft reinforced blocks unavailable in survival on this server. **Replace all unavailable SecurityCraft structural/armor blocks with obtainable hardened steel blocks**, without replacing unrelated functional SecurityCraft components blindly.

Design an irregular military woodland camouflage using available olive/dark green, brown, dark gray, and black hardened steel variants where they exist. Use coherent patches, not checkerboards or uniformly random noise. Inspect real registry IDs, variants, crafting recipes, and server restrictions; do not invent color variants.

Preserve the original hull and turret shapes, dimensions, interior, armor thickness, wheel mounts, suspension, engine, fuel tank, cannons, ammunition storage, computers, wired peripherals, redstone, gearshifts, and block orientations. Retain required block-entity NBT and mechanical connections. Investigate changes to total mass, center of gravity, traction, and clearance. Confirm wheel articulation and turret traverse are unobstructed.

Validate the modified Create schematic palette, block states, buildability, Schematicannon compatibility, and Aeronautics assembly compatibility. Include a bill of materials and exact counts per camouflage variant. If source files do not confirm server-side obtainability, explicitly flag the items needing in-game verification.

Deliver `warzone_tank_hardened_steel_camo.nbt` **only after inspecting and modifying the actual original schematic**; never fabricate a replacement from assumptions.

## 5. Known Vehicle Peripherals

Previously observed names, which may change after rebuild or assembly:

```text
computer_5
player_detector_1
geo_scanner_0
ender_modem_0
createpropulsion:platinum_fluid_tank_block_entity_1
petrochem:medium_engine_1
cbc_firepower_components:compact_cannon_mount_0
minecraft:chest_2
minecraft:chest_3
```

Also installed: six wheel mounts, six redstone relays controlling gearshift direction, advanced computer, wired modem network, Chunkie Turtle, diesel engine, platinum fluid tank, and cannon equipment. Automatically discover and allow reassignment of peripheral names.

## 6. Six-Wheel Controls

The observed hardware mapping:

| Wheel mount | Direction relay |
|---|---|
| `wheel_mount_9` | `redstone_relay_7` |
| `wheel_mount_10` | `redstone_relay_8` |
| `wheel_mount_11` | `redstone_relay_9` |
| `wheel_mount_12` | `redstone_relay_10` |
| `wheel_mount_13` | `redstone_relay_11` |
| `wheel_mount_14` | `redstone_relay_6` |

Actual front/middle/rear and left/right positions are **not yet assigned**. Provide an individual-wheel calibration workflow, gearshift direction checks, and inversion controls.

Discovered wheel API:

```lua
getSteering
getSteeringAngle
setSteering
getExtension
clearBrake
hasTire
isLiftedUp
getSelfId
setBrake
isSteeringOverridden
getSpeed
getTireRadius
getAngularVelocity
isOverstressed
getSubnetworkAnchorId
getSourceId
getStressCapacity
getStressImpact
getBrake
getTouchingFriction
clearSteering
getKind
```

**Do not assume `setSpeed()` exists.** Inspect actual method signatures and arguments. Implement forward/reverse gearshift selection, independent steering/braking, six-wheel steering, turn radius, smooth control, parking brake, emergency stop, wheel-slip and stuck detection, suspension/tire telemetry, and overstress warnings. Investigate available throttle, RPM, and transmission interfaces without inventing them.

## 7. Navigation and Physics Telemetry

First determine how to retrieve world position, dimension, heading, velocity, pitch, roll, angular velocity, physical dimensions, mass, and physics assembly orientation from Aeronautics, Sable, Avionics Reforged, or other installed peripherals. Prefer physics telemetry; use GPS as fallback if needed. Ordinary GPS positioning does not necessarily provide heading. Create a compact diagnostic and identify extra hardware if required.

Then build safe coordinate navigation, queued waypoints, patrol, return to base, obstacle avoidance, incremental route planning, arrival detection, rerouting, and stuck recovery. Account for vehicle footprint, clearance, turning radius, braking distance, slope limits, water, terrain drops, and players. If a route or pose is uncertain, safely stop rather than repeatedly colliding or driving blindly.

## 8. Geo Scanner Terrain Mapping

Inspect scanner method names, scan range, cooldown, coordinate reference frame, energy needs, and performance costs. Map traversable ground, buildings, obstacles, steep slopes, water, drops, and unknown terrain. Convert local readings into world coordinates using vehicle orientation when necessary.

Save terrain maps and share incremental updates with headquarters, avoiding full-map transfers, needless repeated scans, and high-frequency polling. Permit multiple vehicles to contribute to a shared map.

## 9. Fuel and Engine

Observed tank and engine:
```text
createpropulsion:platinum_fluid_tank_block_entity_1
petrochem:medium_engine_1
```

ComputerCraft fluid transfer is confirmed. Implement safe automatic engine refueling, fuel compatibility checking, total available volume, fuel-type display, consumption-rate estimation, runtime and range estimates, configurable reserve threshold, and low-fuel return to base.

**Server configs differ from mod defaults.** An observed diesel engine configuration reported **98,304 SU** and **0.1 mB/t refined diesel consumption**; verify before applying this to a particular engine. Prefer inspection of actual configs and measured deltas. Support multiple fuel tanks or engines through adapters.

## 10. Chunkie Turtle

A Chunkie Turtle sits inside the tank and reportedly loads its chunks. Verify whether it actually follows the moving Aeronautics assembly beyond player render distance and across chunk boundaries, whether it needs fuel or active commands, and the server's constraints. Provide diagnostics; resume persisted software state safely after unload/reload or reboot.

## 11. Cannon and Ammunition Diagnostics

A standard cannon mount has exposed:
```lua
setComputerControl
setTargetAngles
getInfo
isComputerControl
setTargetYaw
fire
assemble
setTargetPitch
```

Observed standard mount names: `cannon_mount_0`, `cannon_mount_2`; `assemble` takes a boolean. Pitch and yaw control, firing, and ammunition transfer were reported working.

**Important quirk:** changing mount kinetic-input RPM may disable computer control. Detect unexpected control loss and restore it only when mode/authorization allows.

The compact mount, `cbc_firepower_components:compact_cannon_mount_0`, was observed exposing inventory methods:
```lua
size
getItemDetail
pullItems
list
pushItems
getItemLimit
```
It previously reported one inventory slot. Do not assume this compact peripheral exposes the standard aim/fire API.

Provide equipment diagnostics for connection, assembly, yaw/pitch, control mode, ammo count/type, mechanical availability, and faults. Keep equipment inactive by default during startup, autonomous navigation, communications loss, and emergency stop. Treat Player Detector data as collision-awareness/notification input, **not** automatic authorization to operate equipment.

## 12. Player Awareness

Use the confirmed `player_detector_1` connection to display nearby players and help prevent vehicle collisions. Inspect actual detector API; support operator notifications, configurable range, and bounded polling. Do not use detection as an autonomous equipment trigger.

## 13. Headquarters UI

Build a polished military-style but readable Advanced Computer/Advanced Monitor interface, adaptive to resolution, with restrained green/amber/red status accents.

Pages:
1. **Fleet** — names, IDs, online state, location, heading, movement mode, fuel, assignment, and last heartbeat.
2. **Map** — vehicles, headings, waypoints, shared terrain, planned routes, zoom/pan/selection.
3. **Manual Drive** — keyboard controls, speed/heading, wheel health, fuel, brake and emergency stop; short control-expiration timeout.
4. **Missions** — destination entry, waypoints, patrol, pause, cancel, return, park, and progress.
5. **Equipment** — diagnostics, status, inventories, operator controls.
6. **Fuel** — reserves, consumption, range/runtime, refueling status.
7. **Diagnostics** — connectivity, wheels, engine, scanner, pose, alarms, recent errors.
8. **Settings** — vehicle hardware mapping, calibration, thresholds, pairing, communications, and authentication.

## 14. Operating States

Use a formal state machine:
```text
PARKED
MANUAL
NAVIGATE
PATROL
RETURN_TO_BASE
PAUSED
EMERGENCY_STOP
RECOVERY
MAINTENANCE
OFFLINE
```

Emergency stopping preempts every other state. Require critical-peripheral validation before enabling movement.

## 15. Communications and Authorization

Implement Ender Modem discovery, vehicle registration, headquarters pairing, authentication, heartbeats, telemetry, acknowledgments, sequence numbers, duplicate-command rejection, timeouts, reconnection, and controlled update frequency. A ComputerCraft computer ID alone does not prove authorization. Prevent unauthorized computers from issuing movement commands. Avoid network flooding or excessive logs.

## 16. Safety and Recovery

Highest priority emergency stop: stop drive input, brake wheels, cancel motion commands, make equipment safe, notify HQ, and lock motion until properly cleared. Stop for loss of communications, critical hardware faults, unreliable navigation, or dangerous terrain.

Persist vehicle identity, calibration, hardware assignments, paired headquarters, home, routes, maps, fuel history, settings, and bounded diagnostic logs. On boot, default to parked with brakes engaged; restore mission data but do **not** resume motion without successful checks and appropriate authorization. Use protected peripheral calls and isolate subsystem errors.

## 17. Performance

Stay within standard ComputerCraft execution/memory limits. Use event-driven architecture, adaptive sampling, cached peripheral references, compact messages, incremental maps, persistent data with limits, and safe loop yields. Avoid console spam and undue multiplayer server lag. No server config edits.

## 18. Installer and Calibration

Provide a first-run setup wizard that:
1. Detects modems, computer, and all peripherals.
2. Registers/pairs headquarters and vehicle.
3. Assigns each wheel to front/middle/rear and left/right.
4. Maps wheel relays and verifies forward/reverse polarity.
5. Calibrates steering, braking, and parking.
6. Detects engine, fuel tank, and compatible fluids.
7. Tests detector, geo scanner, cannon diagnostic connections.
8. Tests reliable pose/heading and chunk loading.
9. Saves configuration and offers isolated reruns.

Clearly report API mismatches and missing hardware.

## 19. Required Files

Deliver **actual working code**, not just pseudocode, with a structure similar to:

```text
MCNet_Vehicle_OS/
  install_vehicle.lua
  install_vehicle_command.lua
  vehicle_os.lua
  vehicle_command.lua
  vehicle_diagnostics.lua
  vehicle_calibration.lua
  startup.lua
  modules/
    communications.lua
    authentication.lua
    driving.lua
    navigation.lua
    terrain_mapping.lua
    fuel_management.lua
    equipment.lua
    persistence.lua
    diagnostics.lua
    interface.lua
  schematics/
    warzone_tank_hardened_steel_camo.nbt
  documentation/
    README.md
    INSTALLATION.md
    HARDWARE_SETUP.md
    PERIPHERAL_API_REFERENCE.md
    TROUBLESHOOTING.md
    MATERIAL_REQUIREMENTS.md
    TEST_REPORT.md
```

Use a maintainable architecture if a different layout works better. Produce downloadable project ZIP and separate NBT after creating and validating real files. Do not claim files exist until they do.

## 20. Verification and Completion Criteria

1. Inspect original modpack and NBT.
2. Identify genuine survival-obtainable hardened steel IDs/colors/recipes.
3. Replace only appropriate SecurityCraft structural/armor entries and validate schematic.
4. Verify all method signatures, wheel mapping, power control, fuel compatibility, scanner APIs.
5. Solve pose/heading or provide precise missing hardware and diagnostic.
6. Verify Chunkie Turtle behavior while moving/unloaded.
7. Implement and test isolated modules, syntax, error handling, state transitions, and HQ communications.
8. Record which features are source-verified, reported in-game, simulated, or still untested.
9. Produce user documentation and deliver full software/schematic artifacts.

**Priority:** functioning survival-compatible vehicle, reliable remote control, safe recoverability, scalable fleet support, and efficient server behavior. If one integration is impossible, report the blocker and keep delivering the remaining functional subsystems.
