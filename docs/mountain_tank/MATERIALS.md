# Mountain tank v2: materials

Counted from `schematics/mountain_tank_v2.nbt`. Recipes are from the mod files on the client. Check them in JEI, because a server can change them.

## Upgrading the tank you have

| Part | Amount | Recipe |
|---|---|---|
| Monstrous Tire | 6 | 4 dried kelp blocks around a shaft |
| Navigation Table | 1 | brass sheet, precision mechanism, brass casing in a column |
| Lodestone compass, and a lodestone at base | 1 | see [Hardware setup](../../MCNet_Vehicle_OS/documentation/HARDWARE_SETUP.md#lodestone-compass) |
| Wired Modem (full block) | 1 | |
| Turtle | 1 | |
| Chunk Controller | 1 | ender eye, 4 iron ingots and redstone. Goes into the turtle |
| Copycat Slope | 16 new, 4 come back from the old hull | |
| Hardened steel | 20: 16 inside the slopes, 4 as blocks | More than that comes back from the old hull |
| Suspension Wrench | 1 | 2 golden sheets, 2 iron sheets, precision mechanism, cogwheel, stick |

Six Large Tires, five copycat layers, a slope layer and three ladders are left over. If you already added a Navigation Table, move it instead.

## Building from nothing

| Camo colour | Block ID | Cubes | Skins | Total | Steel blocks to cut |
|---|---|---|---|---|---|
| 4BO green | `rha:hardsteel_4bo` | 38 | 40 | 78 | 20 |
| Kat brown | `rha:hardsteelkat` | 33 | 24 | 57 | 15 |
| Olive | `rha:hardsteelolive` | 20 | 18 | 38 | 10 |
| Charcoal black | `rha:hardsteelcharcoal` | 15 | 12 | 27 | 7 |
| Jet dark gray | `rha:hardsteeljet` | 7 | 7 | 14 | 4 |
| **Total** | | **113** | **101** | **214** | **56** (504 steel ingots, was 540) |

| Other block | Count | | Other block | Count |
|---|---|---|---|---|
| `copycats:copycat_slope` | 49 | | `createbigcannons:steel_autocannon_barrel` | 4 |
| `computercraft:cable` | 26 | | `minecraft:chest` | 4 |
| `copycats:copycat_layer` | 20 | | `advancedperipherals:geo_scanner` | 1 |
| `copycats:copycat_slab` | 18 | | `advancedperipherals:player_detector` | 1 |
| `copycats:copycat_ladder` | 6 | | `cbc_at:steel_autocannon_silencer` | 1 |
| `create:encased_chain_drive` | 7 | | `computercraft:computer_advanced` | 1 |
| `create:gearbox` | 7 | | `computercraft:wireless_modem_advanced` | 1 |
| `computercraft:redstone_relay` | 6 | | `create:powered_shaft` | 1 |
| `computercraft:wired_modem_full` | 4 | | `createbigcannons:cannon_mount` | 1 |
| `create:gearshift` | 6 | | `createbigcannons:steel_autocannon_breech` | 1 |
| `offroad:wheel_mount` | 6 | | `createbigcannons:steel_autocannon_recoil_spring` | 1 |
| `simulated:black_nameplate` | 6 | | `createpropulsion:platinum_fluid_tank` | 1 |
| `create:copycat_panel` | 5 | | `petrochem:medium_engine` | 1 |
| `computercraft:turtle_normal` | 1 | | `simulated:navigation_table` | 1 |
| `copycats:copycat_slope_layer` | 5 | | `simulated:physics_assembler` | 1 |

Plus 6 `offroad:monstrous_tire` and 1 `advancedperipherals:chunk_controller` for the turtle. Flat modems are part of the `cable` blocks. Add a hopper as described in [Hardware setup](../../MCNet_Vehicle_OS/documentation/HARDWARE_SETUP.md).
