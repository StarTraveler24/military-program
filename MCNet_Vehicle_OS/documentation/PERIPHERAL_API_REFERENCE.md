# Peripheral API reference

Read from the mod files of the pack: Create Aeronautics 1.3.3, Sable 2.0.6, Create Avionics 1.0.0, Advanced Peripherals 0.8.2a, cc-cbc 1.1.1, CC:Tweaked 1.120.2, petrochem 1.3.3.

"Tick" means the call waits for the next server tick (0.05 s). Other calls answer at once. The software runs tick calls side by side so that six wheels cost one tick.

## Wheel mount (`wheel_mount`)

| Method | Notes |
|---|---|
| `setSteering(v)` tick | -1 to 1, in 15 steps each way, 30 degrees at full lock. Positive on a front axle turns right |
| `setBrake(v)` tick | 0 to 1 in 15 steps. Drive force is multiplied by (1 - brake), so partial brake works as the throttle |
| `clearSteering()`, `clearBrake()` tick | Give control back to redstone |
| `getSteering`, `getSteeringAngle`, `isSteeringOverridden`, `getBrake`, `isBrakeOverridden` | |
| `hasTire`, `getTireRadius`, `getExtension`, `getAngularVelocity`, `getTouchingFriction`, `isLiftedUp` | |
| `getSpeed`, `hasSource`, `isOverstressed`, `getStressImpact`, `getStressCapacity`, `getSelfId`, `getSourceId`, `getNetworkId`, `getKind` | From the kinetic base |

- There is no `setSpeed`. Direction comes from the gearshift.
- Settings stay in place when the computer stops.
- `getSelfId()` is the block position packed into 16 hex digits: x 26 bits, z 26 bits, y 12 bits. The software uses it to work out which wheel is which.
- For a vehicle whose front is local -X or +Z, positive `getSpeed()` drives forward. For +X or -Z, negative does.

## Navigation Table (`navigation_table`)

| Method | Notes |
|---|---|
| `getOrientation()` | `{x, y, z, w}`, rotation from vehicle to world. Needs no compass |
| `getHeading()`, `getHeadingRad()` | 0 is south, 90 is east, for the vehicle's local +Z |
| `getRelativeAngle()` | Direction to the target in the vehicle's frame, `atan2(z, x)`, 0 to 360 (table facing up) |
| `getDistanceToTarget()` | Straight-line distance, refreshed about twice a second |
| `getVerticalOffsetToTarget()` | Target height minus table height, live |
| `getClosureRate()` | Blocks per second, positive when approaching |
| `getBearing`, `hasTarget`, `getTargetType` | |
| `getTargetMetadata()` | `{kind = "lodestone", sublevel_id = ...}` or `{kind = "spawn"}` |

**Position:** the table gives direction, distance and height difference to a lodestone at known coordinates. With the orientation, that has one solution. The mods offer no direct "where am I" method.

## Optical Sensor

`hasHit()`, `getDistance()`, `getBlock()`, `getRange()`, `setRange(n)` tick. Up to 15 blocks, measured in the world. Fluids count only with a fluid container in the filter slot.

## Physics Assembler

`isAssembled`, `getMass`, `getCenterOfMass`, `getInertiaTensor`, `getSubLevelId`, `getSubLevelName`, all tick. There is no position method.

## Cannon mount

`setComputerControl(on)`, `isComputerControl()`, `setTargetAngles(yaw, pitch)`, `setTargetYaw`, `setTargetPitch`, `getInfo()`, `assemble(on)`, `fire(on)`, all tick.

`getInfo()` returns `computerControl, assembled, yaw, pitch, targetYaw, targetPitch, yawShaftSpeed, pitchShaftSpeed, x, y, z`.

The regular mount passes items from hoppers to the breech, which holds 5 rounds, but it is not an inventory for ComputerCraft. `pushItems` to it fails.

The compact mount offers only inventory methods.

## Fuel

`tanks()` lists `{name, amount}` without capacity. `pushFluid(to, limit, fluid)` moves fuel. The medium engine holds 4000 mB, and a redstone signal stops it.

## Advanced Peripherals on a moving vehicle

These blocks use their stored position, not their place in the world:

| Block | On an assembled vehicle |
|---|---|
| Geo Scanner `scanBlocks(radius)` | Sees only the vehicle. Radius up to 8 is free, 2 s cooldown |
| Player Detector `getPlayersInRange` | Measures from the wrong place. Use `getOnlinePlayers()` and `getPlayer(name)` |
| Chunky Turtle | Loads the storage area |

## Radio

Sable corrects modem distances for vehicles, so GPS should work on board. The stock `gps.locate()` ignores modems reached over cable, so the vehicle has its own solver.

A wireless modem measures from the lower corner of the block it is attached to, not from the modem itself.
