# Hardware setup

## What the original tank already has

Six wheels with one Redstone Relay and gearshift each, the engine, fuel tank, cannon mount, Player Detector, Geo Scanner, Ender Modem and Advanced Computer. The schematic keeps all of it, in the same place.

## What to add

| Block | Needed for | Where |
|---|---|---|
| Navigation Table with a lodestone compass | Position and heading. **Required for automatic driving** | On the **floor** inside the hull, so the table faces up |
| 3 Optical Sensors facing forward | Seeing walls | On the nose: centre, left corner, right corner |
| 2 Optical Sensors facing down | Seeing edges and water | Overhanging the nose at the left and right corners |
| Wired modem on the Physics Assembler | Noticing that the tank came apart | Already on the tank, only needs a modem |

Manual driving works without any of these.

Without the front sensor and both down sensors, the tank drives itself only over ground a scout has surveyed. One front sensor is enough to start, but the hull corners can then brush a wall.

**Water:** put a filled water bucket in the filter slot of each down sensor. Without it the sensor looks through water to the bottom.

Connect every new block with a wired modem, and right-click the modem so that it turns **red**.

## Lodestone compass

1. Place a lodestone at your base and note its coordinates (look at it and press F3).
2. Right-click it with a compass.
3. Put that compass in the Navigation Table.

An ordinary compass is rejected, because it points at world spawn. Keep the tank at least 1 block from the lodestone. If the lodestone is broken, the tank reports a wrong position, so protect it.

### GPS instead

Four or more GPS host computers with Ender Modems also work, one of them at a different height. They must stay loaded. GPS replies are not protected against forgery, so lodestone is the better choice.

## Placement offsets

Setup asks where the table and sensors sit. Count blocks from the **centre of the six wheels**: in the schematic that is on the middle line (z = 5), a third of a block in front of the middle axle (x = 11). Forward is toward the cannon muzzle.

## Relays

Each relay powers its gearshift from one side only, because redstone from the other sides can leak into the wheel mounts. Setup step 3 finds the right side and wheel for every relay by itself, with the brakes on. It also works if you rename or replace blocks.

## Automatic reload

1. Attach a wired modem to the placed ammo box and another to the receiving inventory. Connect both to the tank computer's wired network and right-click each modem until it turns red.
2. Put loose **Autocannon Cartridges** or **Machine Gun Rounds** in the box. The box must expose `list`, `size` and `pushItems` and allow extraction. The computer cannot unpack a box item stored inside a chest.
3. Check **HQ → Equip**. **Boxes** counts inventory names containing `ammo` or `ammunition`. The tank draws from these first, then from ordinary storage. **Setup → Automatic reload** keeps up to 32 rounds in the receiving inventory, subject to capacity and available stock. **Reload now** requests up to 64.

**Direct** means the selected cannon exposes an inventory, or a compact mount is connected without a hopper. The mount decides which rounds it accepts. An inventory connection alone does not establish aim or fire control. If HQ shows **full or rejected** with an empty input, check the ammunition and whether that mount accepts insertion.

**Feed hopper** is the route for the regular cannon mount, which does not expose an inventory. Put a hopper directly above the mount, spout pointing down, and attach the receiving modem to the hopper. Keep redstone away. Assemble the cannon and remove any ammo container from the breech so it can accept loose rounds. The displayed count is the hopper supply, not the breech count.

Use one receiving mount or hopper per network. Reloading does not fire the cannon.

## Keeping it running

- **Chunk loading:** the Chunky Turtle loads the tank's own storage area. Whether that keeps the ground under a moving tank loaded is not known. See [Troubleshooting](TROUBLESHOOTING.md#does-the-chunky-turtle-keep-the-tank-running).
- **Never switch the computer off while driving** (Ctrl+S, or breaking it). The wheels keep their last brake setting, so the tank would keep rolling. Ctrl+T is safe, because it brakes first.
- For an extra safeguard, add a lever that powers the engine: the medium engine stops while it has a redstone signal.
