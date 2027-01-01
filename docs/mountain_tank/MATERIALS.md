# Mountain tank v2: materials

Counted from `schematics/mountain_tank_v2.nbt`. Recipes are from the mod files on the client. Check them in JEI, because a server can change them.

## Upgrading the tank you have

| Part | Amount | Recipe |
|---|---|---|
| Monstrous Tire | 6 | 4 dried kelp blocks around a shaft |
| Optical Sensor | 5 | amethyst shard, electron tube, brass casing in a column |
| Navigation Table | 1 | brass sheet, precision mechanism, brass casing in a column |
| Lodestone compass, and a lodestone at base | 1 | see [Hardware setup](../../MCNet_Vehicle_OS/documentation/HARDWARE_SETUP.md#lodestone-compass) |
| Wired Modem (full block) | 3 | |
| Wired Modem (flat) | 3 | |
| Networking Cable | 7 | |
| Copycat Slope | 16 new, 8 come back from the old hull | |
| Hardened steel | 20: 16 inside the slopes, 4 as blocks | More than that comes back from the old hull |
| Water bucket | 2 | for the down sensors |
| Suspension Wrench | 1 | 2 golden sheets, 2 iron sheets, precision mechanism, cogwheel, stick |

Six Large Tires, five copycat layers, two slope layers and two ladders are left over. If you already added a Navigation Table and sensors, move those instead.

## Building from nothing

| Camo colour | Block ID | Cubes | Skins | Total | Steel blocks to cut |
|---|---|---|---|---|---|
| 4BO green | `rha:hardsteel_4bo` | 36 | 40 | 76 | 19 |
| Kat brown | `rha:hardsteelkat` | 32 | 23 | 55 | 14 |
| Olive | `rha:hardsteelolive` | 18 | 16 | 34 | 9 |
| Charcoal black | `rha:hardsteelcharcoal` | 14 | 11 | 25 | 7 |
| Jet dark gray | `rha:hardsteeljet` | 6 | 6 | 12 | 3 |
| **Total** | | **106** | **96** | **202** | **52** (468 steel ingots, was 540) |

| Other block | Count | | Other block | Count |
|---|---|---|---|---|
| `copycats:copycat_slope` | 45 | | `createbigcannons:steel_autocannon_barrel` | 4 |
| `computercraft:cable` | 33 | | `minecraft:chest` | 4 |
| `copycats:copycat_layer` | 20 | | `advancedperipherals:geo_scanner` | 1 |
| `copycats:copycat_slab` | 18 | | `advancedperipherals:player_detector` | 1 |
| `copycats:copycat_ladder` | 7 | | `cbc_at:steel_autocannon_silencer` | 1 |
| `create:encased_chain_drive` | 7 | | `computercraft:computer_advanced` | 1 |
| `create:gearbox` | 7 | | `computercraft:wireless_modem_advanced` | 1 |
| `computercraft:redstone_relay` | 6 | | `create:powered_shaft` | 1 |
| `computercraft:wired_modem_full` | 6 | | `createbigcannons:cannon_mount` | 1 |
| `create:gearshift` | 6 | | `createbigcannons:steel_autocannon_breech` | 1 |
| `offroad:wheel_mount` | 6 | | `createbigcannons:steel_autocannon_recoil_spring` | 1 |
| `simulated:black_nameplate` | 6 | | `createpropulsion:platinum_fluid_tank` | 1 |
| `create:copycat_panel` | 5 | | `petrochem:medium_engine` | 1 |
| `simulated:optical_sensor` | 5 | | `simulated:navigation_table` | 1 |
| `copycats:copycat_slope_layer` | 4 | | `simulated:physics_assembler` | 1 |

Plus 6 `offroad:monstrous_tire`. Flat modems are part of the `cable` blocks. Add a hopper and a Chunky Turtle as described in [Hardware setup](../../MCNet_Vehicle_OS/documentation/HARDWARE_SETUP.md).
