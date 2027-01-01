# Mountain tank v2: technical specifications

**Nothing here was measured in the game.** The formulas were read from the installed mod files. The driving results come from a simulation built on them.

![Original and v2 on the same 1-in-2 hill, simulated](../../schematics/mountain_tank_preview/hill_original_vs_v2.png)

*The same hill after up to 14 simulated seconds: the original (left) is stuck on the first step, v2 (right) is climbing.*

## Why the original gets stuck

Its belly is 0.16 blocks above the ground, and solid blocks hang down under the wheels. The first 1-block step hits the hull. In the simulation that stops it at 64 RPM, and **more engine power or stiffer suspension alone hardly helps**.

## Comparison

| | Original 64 RPM / 10 | Original hull 128 / 20 | Original hull 192 / 30 | v2 hull 128 / 20 | v2 hull 192 / 30 | **v2 recommended** |
|---|---|---|---|---|---|---|
| Ground clearance, lowest hull point | 0.16 | 0.23 | 0.25 | 0.98 | 1.00 | 1.37 |
| Mass | 257 | 257 | 257 | 246 | 246 | 246 |
| Centre of gravity above ground | 2.54 | 2.59 | 2.61 | 3.49 | 3.51 | 3.88 |
| Suspension compression, parked | 0.103 to 0.134 | 0.051 to 0.067 | 0.034 to 0.045 | 0.050 to 0.062 | 0.034 to 0.042 | 0.038 to 0.044 |
| Load the springs can carry / weight | 5.5 x | 11.0 x | 16.6 x | 11.5 x | 17.3 x | 15.7 x |
| Load on front / middle / rear axle, % | 38 / 32 / 30 | 38 / 32 / 29 | 38 / 32 / 30 | 36 / 34 / 30 | 36 / 34 / 30 | 36 / 36 / 28 |
| Engine pull / weight | 0.24 | 0.48 | 0.71 | 0.50 | 0.75 | 1.74 |
| Steepest smooth ramp, by pull | 14° | 28° | 45° | 30° | 48° | not limited by pull |
| Steepest block hill climbed, 12 high | none | none | none | 25° | 30° | 35° |
| Highest single step | 0 | 0 | 1 | 2 | 2 | 2 |
| Widest ditch crossed | 3 | 3 | 4 | 4 | 4 | 4 |
| Steepest side slope driven along | none | none | 10° | 45° | 45° | 45° |
| Approach / departure / breakover angle | 19° / 19° / 6° | 25° / 25° / 8° | 27° / 27° / 8° | 56° / 67° / 28° | 56° / 67° / 28° | 59° / 70° / 38° |
| Rollover angle sideways / backward | 60° / 60° | 60° / 60° | 60° / 60° | 60° / 60° | 60° / 60° | 60° / 60° |
| Random hills finished: level, +11°, +18° | 0 / 42, 0 / 42, 0 / 42 | 0 / 42, 0 / 42, 0 / 42 | 0 / 42, 0 / 42, 0 / 42 | 42 / 42, 41 / 42, 25 / 42 | 42 / 42, 42 / 42, 29 / 42 | 42 / 42, 42 / 42, 39 / 42 |
| Top speed, blocks/s | 7.5 | 7.5 | 7.5 | 7.5 | 7.5 | 11.7 |
| Stopping distance from 4 blocks/s | 2.19 | 1.04 | 0.66 | 0.99 | 0.62 | 0.38 |
| Stopping distance from top speed | 3.81 | 1.93 | 1.23 | 1.84 | 1.17 | 1.11 |
| Roll-back in 10 s, full brake, 27° hill | 0.1 blocks | 0.1 blocks | 0.0 blocks | 0.0 blocks | 0.1 blocks | 0.6 blocks |
| Roll-back in 10 s, full brake, 45° hill | 6.4 blocks | 14.9 blocks | 4.4 blocks | 12.0 blocks | 4.9 blocks | 1.0 blocks |
| Turning radius at 2 / 4 blocks/s | 9.6 / 9.5 | 9.5 / 9.4 | 9.5 / 9.4 | 10.5 / 11.5 | 10.5 / 11.4 | 10.7 / 12.0 |
| Engine stress used / available, SU | 6,144 / 98,304 (6%) | 12,288 / 196,608 (6%) | 18,432 / 294,912 (6%) | 12,288 / 196,608 (6%) | 18,432 / 294,912 (6%) | 12,288 / 196,608 (6%) |
| Diesel, mB per tick | 0.10 | 0.10 | 0.10 | 0.10 | 0.10 | 0.10 |

How to read it:

- **Pull and ramps.** On block terrain the mod pushes wheels straight up, so a stepped hill is not limited by pull until about 30°. Above that, the sides of the steps push back and pull matters. The "smooth ramp" row applies only to tilted surfaces such as another vehicle.
- **Random hills** are 42 drives per column over 14 generated landscapes at 2, 3 and 4 blocks/s, with no steering around obstacles. Natural terrain with a good route is easier.
- **"None" and "0" for the original** mean it did not finish in the simulation. Your tank may manage some of these in the game.
- **Rollover angle** is capped at 60°, where the mod stops supporting the wheels. By balance alone it would be 71° sideways and 73° backward.
- **Hill climbing** is a 12-block-high staircase with a sharp top edge, tested in 5° steps.
- **Diesel** is 1 mB per 5 ticks times engine load, with load counted as at least half. All configurations load the engine 6%. Gasoline lasts longer and raw petroleum far less.

## The wheel formula

Read from `WheelMountBlockEntity` in create-aeronautics 1.3.3. S is suspension strength, v is speed.

| Force per wheel | Formula | Result |
|---|---|---|
| Spring | 400 x S x spring multiplier x compression, up to 0.65 blocks | S 50 x 0.60 = 12,000 per block |
| Damping | 10 x S x v | More strength, less bounce |
| Drive | RPM x 1.75 x drive multiplier x (1 - brake) | Does not depend on load or tire size |
| Rolling resistance and brake | 20 x S x (0.075 + 0.3 x brake) x v | More strength brakes better and lowers top speed |
| Sideways grip | 12 x S x grip multiplier x v | |

Strength above the weight a wheel carries (42 to 59 here) has no further effect on that wheel, so 50 is close to the useful maximum.

Two facts shaped the design:

- **Forces act at the wheel centre, not at the ground.** Larger tires add clearance without making the tank easier to tip.
- **Tires have no collision.** Only the hull can get caught.

## What was changed, and why

| Change | Reason |
|---|---|
| Monstrous Tires (radius 2.0, was 1.25) | +0.75 clearance |
| Wheels 0.375 lower | +0.375 clearance. -0.75 is possible but raises the centre of gravity |
| Wheels 1 block further out | Tires clear the side armour, and the track grows from 6 to 8 blocks |
| Front wheels 0.5 forward, rear 0.5 back | Longer wheelbase, and the tires no longer overlap |
| Strength 50, spring x 0.60 | Strong damping with a softer spring. Strength 20 to 40 works too, but finished fewer hills |
| Drive x 3.5 | Needed above 30°. Costs no stress and no fuel |
| 128 RPM, not 192 | The multiplier gives the same pull at lower shaft speed |
| Blocks under the wheels removed, belly sides sloped | They were the first thing to hit the ground |
| Tail cut back in two slopes | Departure angle 19° to 70° |
| Belly kept and its four gaps filled | Every drivetrain block, relay and wheel mount still has armour below it |
| Navigation Table built in, modem saved switched on | Its position is known to the software |
| Bare copycat ladder inside the rear replaced by a Chunky Turtle | Keeps the tank loaded (not confirmed in the game) |

![Side view: original and v2](../../schematics/mountain_tank_preview/side_original_vs_v2.png)

### What it costs

- The centre of gravity is 1.3 blocks higher above the ground.
- The turning circle is about 1 to 2.5 blocks wider.
- The nose is exactly the original one. No Optical Sensors are fitted, so the tank cannot see obstacles by itself.
- The side blocks that covered the lower half of the wheels are gone. Whether that matters in combat was not checked.
- The ladder is out of reach from level ground.

## How sure is this?

The chosen settings were tested again with wrong assumptions, on the 84 steeper random hills:

| Assumption | Finished |
|---|---|
| As designed | 81 / 84 |
| Tank 25% heavier | 78 / 84 |
| Tank 20% lighter | 84 / 84 |
| Hull much more slippery (0.3, not 1.0) | 81 / 84 |
| Slippery ground (grip 0.6, not 1.0) | 75 / 84 |

On 120 drives over landscapes not used for tuning, it finished all 120 at +11° and 112 at +18°.

Known weak points of the model: block masses not listed by a mod are taken as 1, hull contact is simplified, terrain is whole blocks only, and there is no server lag, water, trees or damage.

## Other options that were checked

| Option | Result |
|---|---|
| **Independent suspension** | Already there. Every Offroad wheel has its own spring and ray |
| **Eight wheels** (simulated) | Better on the steepest ground: 119 of 120 hills at +18° (six wheels: 112), and it climbs the 45° staircase. It needs a new axle with two gearshifts and relays inside the armoured drive bay, where there is no free space for the relays. Worth doing only if v2 proves too weak on hills over 35° |
| **offroadstepup** mounts (centered, compact, lateral) | Same physics as the normal mount. **Not used:** Create Avionics gives computer control only to the normal wheel mount, so steering and brakes from ComputerCraft would be lost. Read from the mod files, not tried |
| **offroadstepup** transmission and speed controller | Not needed. Brakes already act as the throttle and the engine is 6% loaded |
| **Tracks** (aero_no_horizon) | No ComputerCraft support found, so no automatic driving |
| **Sticky tires** (Lift-n-Load slime tires) | Pull the tank onto surfaces. Not modelled. A possible experiment for cliffs |
| **192 RPM with drive x 4** | Pull could lift the nose at full throttle |

## Reproduce it

```
python tools/schematic/mountain_tank.py schematics/warzone_tank_hardened_steel_camo.nbt schematics/mountain_tank_v2.nbt
python tools/schematic/verify_mountain.py schematics/warzone_tank_hardened_steel_camo.nbt schematics/mountain_tank_v2.nbt "<instance>/mods"
python tools/schematic/mountain_eval.py schematics/warzone_tank_hardened_steel_camo.nbt schematics/mountain_tank_v2.nbt
python tools/schematic/render_tank.py schematics/warzone_tank_hardened_steel_camo.nbt schematics/mountain_tank_v2.nbt schematics/mountain_tank_preview
```

No extra Python packages are needed. The verifier checks the NBT round trip, positions, palette, every block ID and new block state against the mods folder, the wired network, the drivetrain, wheel settings, modem state, turtle upgrade, nose, armour under the drivetrain and the camouflage skins.
