-- Scout turtle: surveys terrain with a Geo Scanner and sends it to headquarters.
-- Advanced Turtle with a Geo Scanner on one side and an Ender Modem on the other.
package.path = "/mcnet/modules/?.lua;" .. package.path
local util = require("util")
local store = require("persistence")
local auth = require("authentication")
local comms = require("communications")
local hardware = require("hardware")
local terrain = require("terrain_mapping")

if not turtle then printError("The scout program runs on a turtle.") return end
local cfg = store.load("scout.dat", {})
cfg.code = cfg.code or auth.newCode()
cfg.name = cfg.name or "Scout " .. os.getComputerID()
store.save("scout.dat", cfg)
local map = terrain.new("map")
local found = hardware.discover()
local scanner, modem = found.scanner[1], found.modem[1]
local DIRS = { { 0, -1, "north" }, { 1, 0, "east" }, { 0, 1, "south" }, { -1, 0, "west" } }
local pos, status, surveying, stop = nil, "idle", false, false

local link = comms.newLink(cfg.code, "V", function(ch, r, m) if modem then pcall(peripheral.call, modem, "transmit", ch, r, m) end end)

local function turnTo(d)
  while pos.d ~= d do
    if (pos.d % 4) + 1 == d then turtle.turnRight() pos.d = pos.d % 4 + 1
    else turtle.turnLeft() pos.d = (pos.d - 2) % 4 + 1 end
  end
end
local function up() if turtle.up() then pos.y = pos.y + 1 return true end end
local function down() if turtle.down() then pos.y = pos.y - 1 return true end end
local function go(x, z)
  while pos.x ~= x or pos.z ~= z do
    if stop then return false, "stopped" end
    local d = pos.x < x and 2 or (pos.x > x and 4 or (pos.z < z and 3 or 1))
    turnTo(d)
    if turtle.forward() then pos.x, pos.z = pos.x + DIRS[d][1], pos.z + DIRS[d][2]
    elseif not up() then return false, "blocked, or out of fuel" end
  end
  return true
end
-- Fly about 4 blocks above whatever is below.
local function settle()
  local n = 0
  while not turtle.detectDown() and n < 60 and pos.y > -60 do if not down() then break end n = n + 1 end
  for _ = 1, 4 do up() end
end

local function scan()
  for _ = 1, 8 do
    local ok, r, err = pcall(peripheral.call, scanner, "scanBlocks", 8)
    if ok and type(r) == "table" then
      terrain.fromScan(map, r, pos.x, pos.y, pos.z, 8)
      return true
    end
    status = "scanner: " .. tostring(ok and err or r)
    sleep(1)
  end
  return false, status
end

local function survey(w, l)
  local need = (math.ceil(w / 16) * l + w) * 1.3 + 100
  local level = turtle.getFuelLevel()
  if level ~= "unlimited" and level < need then return false, ("needs about %.0f fuel, has %.0f"):format(need, level) end
  local x0, y0, z0, d0 = pos.x, pos.y, pos.z, pos.d
  local rows = 0
  for x = 8, math.max(8, w - 1), 16 do
    rows = rows + 1
    local a, b, s = 8, math.max(8, l - 1), 16
    if rows % 2 == 0 then a = 8 + math.floor((b - 8) / 16) * 16 b, s = 8, -16 end
    for z = a, b, s do
      status = ("surveying %.0f, %.0f"):format(x0 + x, z0 + z)
      local ok, err = go(x0 + x, z0 + z)
      if not ok then return false, err end
      settle()
      ok, err = scan()
      if not ok then return false, err end
    end
  end
  status = "returning"
  local ok, err = go(x0, z0)
  if not ok then return false, err end
  while pos.y > y0 do if not down() then break end end
  while pos.y < y0 do if not up() then break end end
  turnTo(d0)
  return true
end

local function radio()
  if not modem then while true do os.pullEvent("mcnet_never") end end
  util.call(modem, "open", link.channel)
  while true do
    local _, side, ch, _, msg = os.pullEvent("modem_message")
    if side == modem and ch == link.channel then
      local kind, b = link.receive(msg)
      if kind == "cmd" then
        if b.c == "name" and type(b.a) == "string" then cfg.name = b.a:sub(1, 20) store.save("scout.dat", cfg) link.acknowledge(b.id, true)
        else link.acknowledge(b.id, false, "scout has no such command") end
      end
    end
  end
end
local function reporter()
  local n = 0
  while true do
    n = n + 1
    if n % 4 == 0 then
      link.send("st", { id = os.getComputerID(), name = cfg.name, kind = "scout", st = surveying and "NAVIGATE" or "PARKED", why = status, alarms = {},
        pose = { ok = pos ~= nil, x = pos and pos.x, y = pos and pos.y, z = pos and pos.z, h = pos and (pos.d - 1) * 90, src = "scout" } })
    end
    -- Keep unsent tiles until headquarters is actually listening.
    if link.lastHeard > 0 and link.age() < 5000 then
      local t = map.takeDirty(2)
      if #t > 0 then link.send("tile", t) end
    end
    if n % 20 == 0 then map.flush(6) end
    sleep(0.5)
  end
end

local function askNum(q)
  while true do write(q .. ": ") local v = tonumber(read()) if v then return math.floor(v) end print("Type a whole number.") end
end
local function askDir()
  while true do
    write("Facing (north, east, south, west): ")
    local v = read():lower()
    for i, d in ipairs(DIRS) do if d[3] == v or (v ~= "" and d[3]:sub(1, #v) == v) then return i end end
  end
end
local function menu()
  while true do
    term.clear() term.setCursorPos(1, 1)
    print("Scout: " .. cfg.name)
    print("Scanner " .. (scanner and "ok" or "MISSING") .. ", modem " .. (modem and "ok" or "MISSING"))
    print("HQ " .. (link.lastHeard > 0 and link.age() < 5000 and "connected" or "not connected") .. ", fuel " .. tostring(turtle.getFuelLevel()))
    print("Last: " .. status)
    print("")
    print("1 Survey an area")
    print("2 Scan here only")
    print("3 Pairing code")
    print("4 Refuel from inventory")
    write("> ")
    local c = read()
    if (c == "1" or c == "2") and scanner then
      print("Turtle position (F3, targeted block):")
      pos = { x = askNum("X"), y = askNum("Y"), z = askNum("Z"), d = 1 }
      if c == "1" then
        pos.d = askDir()
        print("The area runs east and south from here.")
        local w, l = askNum("Blocks east"), askNum("Blocks south")
        surveying, stop = true, false
        print("Working. Press Q to stop.")
        local ok, err
        parallel.waitForAny(function() ok, err = survey(w, l) end, function()
          repeat local _, k = os.pullEvent("key") if k == keys.q then stop = true end until false
        end)
        surveying = false
        status = ok and "survey finished" or "stopped: " .. tostring(err)
      else
        local ok, err = scan()
        status = ok and "scan finished" or tostring(err)
      end
    elseif c == "3" then print(cfg.code) print("Press Enter") read()
    elseif c == "4" then
      for i = 1, 16 do turtle.select(i) turtle.refuel() end
      turtle.select(1)
    end
  end
end
parallel.waitForAny(radio, reporter, menu)
