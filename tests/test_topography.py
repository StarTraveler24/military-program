"""Render HQ rows using a simulated CC color terminal without CC_ROM."""
from pathlib import Path
from lupa.lua52 import LuaRuntime


def display():
    lua = LuaRuntime()
    lua.globals().modules = str(Path(__file__).resolve().parents[1] / "MCNet_Vehicle_OS/modules/?.lua")
    lua.execute("""
    package.path = modules .. ";" .. package.path
    colors = {toBlit=function(c) return c end}
    for i, k in ipairs({"white","orange","magenta","lightBlue","yellow","lime","pink","gray",
                        "lightGray","cyan","purple","blue","brown","green","red","black"}) do
      colors[k] = string.format("%x",i-1)
    end
    rows, labels = {}, {}
    local x,y
    window = { create=function() return {
      setCursorPos=function(a,b) x,y=a,b end,
      setTextColor=function() end, setBackgroundColor=function() end,
      write=function(s) labels[x]=s end,
      blit=function(s,f,b) rows[y]={s,f,b} end
    } end }
    ui = require("interface")
    d = ui.new({getSize=function() return 51,19 end, setPaletteColor=function() end})
    t = require("terrain_mapping")
    """)
    return lua


def test_topography():
    display().execute("""
    local cells={{t.WATER,60},{t.GROUND,61},{t.GROUND,64},{t.GROUND,67},
                 {t.GROUND,75},{t.OBSTACLE,62},{t.DROP,61},{t.UNKNOWN}}
    local map={get=function(x,z) return table.unpack(cells[x]) end}
    d.map(1,1,8,1,map,4.5,0,1,64,{})
    assert(rows[1][3]=="b9dc26af")
    assert(rows[1][1]=="  | |   ")
    d.map(1,1,8,1,map,4.5,0,1,64,{{x=3,z=0,ch="H",fg=colors.magenta}})
    assert(rows[1][1]:sub(3,3)=="H" and rows[1][3]:sub(3,3)=="f")
    d.mapKey(2,64)
    assert(labels[2]=="Water")
    for x,s in pairs(labels) do assert(x+#s-1<=51) end
    """)


if __name__ == "__main__":
    test_topography()
