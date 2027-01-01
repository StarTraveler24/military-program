# Mountain tank v2: installation

**Not driven in the game yet.** Build it in a creative test world first. Keep the original tank, or at least its schematic, until v2 passes the test drive below.

![Front view](../../schematics/mountain_tank_preview/mountain_tank_v2_front.png)

## Option A: build it from the schematic

1. Copy `schematics/mountain_tank_v2.nbt` into the `schematics` folder of your Minecraft instance.
2. Place it with a Schematicannon, or directly in creative. **Leave 2 free blocks under it and on both sides**, because the tires are larger than the hull.
   The Schematicannon needs a plain Turtle in its supplies, not a Chunky one.
3. Check that every wheel mount holds a Monstrous Tire. Put in any that are missing.
4. Compare the wheel settings with the table below. Create is set up to keep them, but check at least one wheel.
5. Go on with "After building".

## Option B: convert the tank you have

Park on level ground, disassemble, and support it on blocks. Coordinates are schematic coordinates: x counts from the barrel tip to the rear, y from the bottom, z from right to left.

1. **Clear the wheels.** Remove the blocks at y = 0 under the wheels (x = 7, 11, 14 at z = 2 and 8) and the lowest ladder rung on each side (x = 9).
2. **Slope the belly sides.** At y = 0, replace x = 7, 11, 14 at z = 3 and 7 with Copycat Slopes, upside down, rising outward.
3. **Cut the tail.** Remove the row at y = 0, x = 15 and the five thin plates at y = 1, x = 16. Turn y = 0, x = 14, z = 4 to 6 and y = 1, x = 15, z = 2 to 8 into upside-down slopes rising to the rear.
4. **Close the belly.** Put hardened steel in the four gaps at y = 0: x = 9 and 12, z = 4 and 6.
5. **Move the nameplates** from y = 2 up to y = 4, against the top rail, so the tires do not hide them.
6. **Add the table, modem and turtle.** Navigation Table at (13, 3, 4), full-block Wired Modem at (14, 3, 4), and the turtle at (14, 3, 5) in place of the bare copycat ladder. The modem joins the cable right below it.
7. Swap the tires and apply the settings below.

## Wheel and engine settings

| Setting | How | Value |
|---|---|---|
| Engine speed | Value panel on the engine | **128 RPM** |
| Suspension strength | Value panel on each wheel mount | **50** |
| Height | Suspension Wrench | **-0.375** (wheel down, tank up) |
| Outward | Suspension Wrench | **+1.0** |
| Along the tank | Suspension Wrench | front and middle **0.5 toward the nose**, rear **0.5 toward the tail** |
| Spring | Suspension Wrench | **x 0.60** |
| Drive | Suspension Wrench | **x 3.5** |
| Grip | Suspension Wrench | x 1.0 |

The wrench counts "along the tank" in opposite directions on the two sides. In the saved data the right side is -0.5, -0.5, +0.5 and the left side is +0.5, +0.5, -0.5. Look at the wheel, not at the sign.

**Gentle first drive:** start with drive x 1.0. The tank then pulls like an ordinary 128 RPM tank. Raise it to 3.5 once direction and brakes are right.

## After building

1. **Make the turtle chunky.** The schematic contains a plain turtle, because Create cannot load a schematic with an upgraded one. Put a Chunk Controller in the turtle's **selected slot** and run `equip left` on it. If you built the tank by hand, a ready-made Chunky Turtle works too.
2. Check that the modem next to the turtle is **red**. It is saved switched on. If you placed it yourself, right-click it once.
3. Put the lodestone compass in the Navigation Table.
4. Fuel the engine and assemble the tank.
5. Run the vehicle setup **from the start**. Old values for table height and top speed are wrong for this tank.

**No Optical Sensors are fitted**, so the tank cannot see walls or drops. Watch it during automatic driving.

The ladder now ends about 2.4 blocks above level ground. Board from a raised block.

## Test drive

Do these in order and stop at the first failure. Write down what you see, because these results replace the simulated ones.

| # | Test | Expected |
|---|---|---|
| 1 | Park on level ground | Sits level, about 1.4 blocks of air under the belly |
| 2 | Drive and brake at low speed | Straight, stops in under 1 block |
| 3 | One 1-block step | Climbs without the hull touching |
| 4 | Hill, 1 up per 3 along, then 1 per 2 | Climbs without stopping |
| 5 | Park halfway up with brakes on | Does not roll |
| 6 | Drive along the side of a gentle hill, then a steeper one | No wheel lifts for long |
| 7 | One 2-block step, slowly | Climbs |
| 8 | Natural hills at 3 blocks/s | Keeps moving |

**If it bounces:** lower spring to 0.50. This gives up 2-block steps. **If it jerks:** lower drive to 2.5. **If it drags on steps:** height -0.5.
