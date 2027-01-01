-- Hardware report and in-game checks. Drives nothing.
package.path = "/mcnet/modules/?.lua;" .. package.path
local util = require("util")
local config = require("config")
local hardware = require("hardware")
local diagnostics = require("diagnostics")
local poseLib = require("pose")
local store = require("persistence")

local cfg = config.load()
local found, all = hardware.discover()
hardware.assign(cfg, found)
local out = {}
local function p(s) out[#out + 1] = s print(s) end
local function result(name, ok, note)
  if term.isColor() then term.setTextColor(ok == true and colors.lime or (ok == nil and colors.gray or colors.red)) end
  write(ok == true and "PASS " or (ok == nil and "SKIP " or "FAIL "))
  term.setTextColor(colors.white)
  print(name .. (note and ": " .. note or ""))
  out[#out + 1] = (ok == true and "PASS " or (ok == nil and "SKIP " or "FAIL ")) .. name .. (note and ": " .. note or "")
end

term.clear() term.setCursorPos(1, 1)
p("Vehicle diagnostics " .. config.VERSION)
result("Advanced computer", term.isColor())
result("Wireless modem", cfg.hw.modem ~= nil, cfg.hw.modem)
for _, w in ipairs(hardware.layout(cfg.hw.wheels, cfg.forward)) do
  local rpm = util.call(w.name, "getSpeed")
  result(w.label .. " wheel", rpm ~= nil and util.call(w.name, "hasTire") == true, ("%s rpm, tire %s"):format(tostring(rpm), tostring(util.call(w.name, "hasTire"))))
end
if #cfg.hw.wheels == 0 then result("Wheels", false, "none connected") end
if cfg.hw.assembler then
  result("Assembled", util.call(cfg.hw.assembler, "isAssembled") == true, "mass " .. tostring(util.call(cfg.hw.assembler, "getMass")))
else result("Physics Assembler", nil, "not cabled") end

if cfg.hw.nav then
  local q = util.call(cfg.hw.nav, "getOrientation")
  result("Orientation", type(q) == "table" and #q == 4, type(q) == "table" and ("%.3f %.3f %.3f %.3f"):format(q[1], q[2], q[3], q[4]) or nil)
  result("Compass target", util.call(cfg.hw.nav, "hasTarget") == true, tostring(util.call(cfg.hw.nav, "getTargetType")))
  local meta = util.call(cfg.hw.nav, "getTargetMetadata")
  if type(meta) == "table" then p("  metadata " .. textutils.serialise(meta, { compact = true })) end
  p(("  relative %s  distance %s  height %s"):format(tostring(util.call(cfg.hw.nav, "getRelativeAngle")),
    tostring(util.call(cfg.hw.nav, "getDistanceToTarget")), tostring(util.call(cfg.hw.nav, "getVerticalOffsetToTarget"))))
  local pose = poseLib.new(cfg)
  if cfg.gpsCode and cfg.hw.modem then
    local gps = require("private_gps")
    local rx = gps.newReceiver(cfg.gpsCode, poseLib.solveGps)
    local x, y, z, t = gps.once(rx, cfg.hw.modem)
    if x then pose.setGps(x, y, z, t) end
    result("Private GPS", x ~= nil, x and ("%.0f hosts"):format(rx.heard) or y)
    for _, o in pairs(rx.hosts) do p(("  host %d at %d, %d, %d, %.1f away"):format(o.id, o.x, o.y, o.z, o.dist)) end
  end
  pose.update()
  result("Position", pose.ok, pose.ok and ("%.1f %.1f %.1f heading %.0f"):format(pose.x, pose.y, pose.z, pose.heading) or pose.reason)
else result("Navigation Table", nil, "not fitted") end

for _, n in ipairs(found.optical) do
  result("Optical " .. n, util.call(n, "getDistance") ~= nil, ("%s at %s"):format(tostring(util.call(n, "getBlock")), tostring(util.call(n, "getDistance"))))
end
if cfg.hw.engine then result("Engine tank", type(util.call(cfg.hw.engine, "tanks")) == "table", textutils.serialise(util.call(cfg.hw.engine, "tanks") or {}, { compact = true })) end
if cfg.hw.cannon then
  local i = util.call(cfg.hw.cannon, "getInfo")
  result("Cannon mount", type(i) == "table", i and ("assembled %s, shafts %s/%s"):format(tostring(i.assembled), tostring(i.yawShaftSpeed), tostring(i.pitchShaftSpeed)))
end
if cfg.hw.scanner then
  -- The mounted scanner reads the vehicle's own storage area, not the world.
  local ok, r, err = pcall(peripheral.call, cfg.hw.scanner, "scanBlocks", 8)
  if ok and type(r) == "table" then
    local own, ground = 0, 0
    for _, b in ipairs(r) do
      if tostring(b.name):find("wheel_mount") or tostring(b.name):find("hardsteel") then own = own + 1 end
      if tostring(b.name):find("dirt") or tostring(b.name):find("grass_block") or tostring(b.name):find("minecraft:stone$") or tostring(b.name):find("sand") then ground = ground + 1 end
    end
    p(("  Geo Scanner: %.0f blocks, %.0f of the vehicle, %.0f natural ground"):format(#r, own, ground))
    p(ground > 0 and "  It can see terrain. Please report this result." or "  It only sees the vehicle, as expected.")
  else p("  Geo Scanner: " .. tostring(r) .. " " .. tostring(err)) end
end

p("")
p("Free disk: " .. math.floor(fs.getFreeSpace("/mcnet") / 1024) .. " KB")
local a = store.load("alive.dat")
if a then p("Last heartbeat: " .. os.date("!%m-%d %H:%M:%S", a.t / 1000) .. " UTC, state " .. tostring(a.st)) end

local file = "/mcnet/data/report.txt"
fs.makeDir("/mcnet/data")
local f = fs.open(file, "w")
f.write(table.concat(out, "\n") .. "\n\n" .. diagnostics.report(found, all))
f.close()
print("Full report with every method: edit " .. file)
