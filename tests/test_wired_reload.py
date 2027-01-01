"""Exercise wired discovery and automatic reload without a CC_ROM."""
from pathlib import Path
from lupa.lua52 import LuaRuntime


def test_wired_reload():
    lua = LuaRuntime()
    lua.globals().modules = str(Path(__file__).resolve().parents[1] / "MCNet_Vehicle_OS/modules/?.lua")
    lua.execute("""
    package.path = modules .. ";" .. package.path
    local hardware = require("hardware")
    local box = "createbigcannons:autocannon_ammo_container_0"
    local mount = "cbc_firepower_components:compact_cannon_mount_0"
    local hopper = "minecraft:hopper_0"
    local chest = "minecraft:chest_0"
    local round = "createbigcannons:autocannon_cartridge"
    local inv = {
      [box] = {{name="createbigcannons:empty_autocannon_cartridge", count=9},
               {name=round, count=40}},
      [chest] = {{name=round, count=50}},
      [mount] = {}, [hopper] = {}
    }
    local names = {chest, box, mount}
    local reject = false
    peripheral = {
      getNames=function() return names end,
      getMethods=function() return {"list","pushItems","size"} end,
      getType=function() return "inventory" end,
      call=function(n, method, target, slot, limit)
        if method == "list" then return inv[n] end
        if method ~= "pushItems" then error(method) end
        if reject then return 0 end
        local src = inv[n][slot]
        local dst = inv[target]
        dst[1] = dst[1] or {name=src.name, count=0}
        local amount = math.min(src.count, limit)
        dst[1].count = dst[1].count + amount
        src.count = src.count - amount
        if src.count == 0 then inv[n][slot] = nil end
        return amount
      end
    }
    local cfg = {hw={}, autoReload=true}
    hardware.assign(cfg, hardware.discover())
    local e = require("equipment").new(cfg, function() end)
    e.update()
    assert(e.report().direct and e.report().boxes == 1)
    assert(inv[mount][1].count == 32 and inv[mount][1].name == round)
    assert(inv[box][2].count == 8 and inv[chest][1].count == 50)
    e.update()
    assert(inv[box][2].count == 8)
    inv[mount][1].count = 30
    reject = true
    e.update()
    assert(e.report().loadStatus == "full or rejected")
    reject = false
    e.update()
    assert(inv[mount][1].count == 32 and inv[box][2].count == 6)
    names = {hopper, box, chest}
    hardware.assignAmmo(cfg.hw, hardware.discover())
    e.update()
    assert(not e.report().direct and e.report().feeder)
    assert(inv[hopper][1].count == 32 and inv[chest][1].count == 24)
    assert(inv[box][1].count == 9)
    cfg.autoReload = false
    inv[hopper][1].count = 20
    e.update()
    assert(inv[hopper][1].count == 20)
    assert(e.reload(25) and inv[hopper][1].count == 25)
    names = {chest}
    hardware.assignAmmo(cfg.hw, hardware.discover())
    assert(not e.reload() and e.report().boxes == 0)
    """)


if __name__ == "__main__":
    test_wired_reload()
