"""Standalone equipment tests, no CC_ROM required."""
from pathlib import Path
from lupa.lua52 import LuaRuntime


def test_tracking():
    lua = LuaRuntime()
    lua.globals().modules = str(Path(__file__).resolve().parents[1] / "MCNet_Vehicle_OS/modules/?.lua")
    lua.execute("""
    package.path = modules .. ";" .. package.path
    local player = {x=0, y=9, z=10, dimension="world"}
    local yaw, pitch, calls, fired = nil, nil, 0, false
    peripheral = {call = function(device, method, a, b)
      if method == "getPlayer" then assert(a == "Steve") return player end
      if method == "getDimension" then return "world" end
      if method == "setTargetAngles" then yaw, pitch, calls = a, b, calls+1 end
      if method == "fire" and a then fired = true end
      if method == "getInfo" then return {assembled=true, computerControl=true} end
    end}
    local cfg = {hw={cannon="mount", environment="env", detector="players"}}
    local e = require("equipment").new(cfg, function() end)
    local pose = {ok=true, attitude=true, x=0, y=10, z=0, q={0,0,0,1}}
    local function follow() e.follow(pose, function() return false end) end
    e.update()
    assert(not e.track("Steve"))
    assert(e.arm(true))
    assert(e.track("Steve"))
    follow()
    assert(yaw == 0 and pitch == 0)
    player.x, player.y, player.z = 10, 19, 0
    follow()
    assert(yaw == -90 and math.abs(pitch-45)<0.001)
    pose.q = {0,1,0,0}
    follow()
    assert(yaw == 90)
    player.dimension = "other"
    follow()
    assert(not e.target and calls == 3)
    assert(e.track("Steve"))
    player = {}
    follow()
    assert(not e.target and calls == 3)
    assert(e.track("Steve"))
    assert(e.aim(1,2) and not e.target)
    assert(e.track("Steve"))
    assert(e.track(false) and not e.target)
    assert(e.track("Steve"))
    e.safe()
    assert(not e.target and not e.armed and not fired)
    """)


if __name__ == "__main__":
    test_tracking()
