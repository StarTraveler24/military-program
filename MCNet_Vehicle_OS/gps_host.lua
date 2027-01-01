-- Private GPS host: tells your own vehicles where they are.
-- Needs an Ender Modem. Four or more hosts make a network.
package.path = "/mcnet/modules/?.lua;" .. package.path
local util = require("util")
local store = require("persistence")
local auth = require("authentication")
local comms = require("communications")
local gps = require("private_gps")

local function color(c) if term.isColor() then term.setTextColor(c) end end
local function head(t)
  term.clear() term.setCursorPos(1, 1)
  color(colors.lime) print(t) color(colors.white) print("")
end
local function askWhole(q, default)
  while true do
    write(q .. (default and " [" .. default .. "]" or "") .. ": ")
    local s = read()
    local v = s == "" and default or tonumber(s)
    if v and v == math.floor(v) then return v end
    print("Please type a whole number.")
  end
end

local function setup(cfg)
  head("Private GPS host setup")
  print("GPS code of your network. For the first host, just press Enter to make a new one.")
  while true do
    write("Code" .. (cfg.code and " [keep]" or "") .. ": ")
    local s = read()
    if s == "" then cfg.code = cfg.code or auth.newCode() break end
    local ok, why = auth.cleanCode(s)
    if ok then cfg.code = s break end
    print(why)
  end
  print("")
  print("Look at THIS COMPUTER (not the modem), press F3 and read 'Targeted Block'.")
  cfg.x, cfg.y, cfg.z = askWhole("X", cfg.x), askWhole("Y", cfg.y), askWhole("Z", cfg.z)
  store.save("gps.dat", cfg)
  head("Your GPS code")
  color(colors.yellow) print(cfg.code) color(colors.white)
  print("")
  print("Type it on every other GPS host and in vehicle setup. Keep it secret: with it, someone could send your vehicles false positions.")
  print("") write("Press Enter") read()
  return cfg
end

local cfg = store.load("gps.dat", {})
if not (cfg.code and cfg.x and cfg.y and cfg.z) then cfg = setup(cfg) end

local function serve()
  local rx = gps.newReceiver(cfg.code, function() end)
  local modem = comms.findModem()
  local showCode, sent, again = false, 0, false
  if modem then util.call(modem, "open", rx.channel) end

  local function draw()
    local w, h = term.getSize()
    local y = 0
    local function line(text, c)
      y = y + 1
      if y > h then return end
      term.setCursorPos(1, y) term.clearLine() color(c or colors.lightGray)
      term.write(text:sub(1, w))
    end
    line("Private GPS host " .. os.getComputerID(), colors.lime)
    line(("This computer  %d, %d, %d"):format(cfg.x, cfg.y, cfg.z))
    if modem then line("Beacons sent   " .. sent) else line("No Ender Modem found", colors.red) end
    line(showCode and "Code  " .. cfg.code or "Code  hidden, press C")
    line("")
    local list, pts, bad = {}, { cfg }, 0
    for _, o in pairs(rx.hosts) do if util.now() - o.t < 3000 then list[#list + 1] = o pts[#pts + 1] = o end end
    table.sort(list, function(a, b) return a.id < b.id end)
    for _, o in ipairs(list) do
      local want = math.sqrt((o.x - cfg.x) ^ 2 + (o.y - cfg.y) ^ 2 + (o.z - cfg.z) ^ 2)
      local ok = math.abs(want - o.dist) < 0.1
      if not ok then bad = bad + 1 end
      if y < h - 4 then
        line(("Host %-5d %s"):format(o.id, ok and "OK" or ("should be %.1f away, is %.1f"):format(want, o.dist)), ok and colors.lime or colors.red)
      end
    end
    local msg, c
    if bad > 1 and bad == #list then msg, c = "THIS computer's coordinates are wrong. Press S", colors.red
    elseif bad > 0 then msg, c = "Check the coordinates of the host in red", colors.red
    elseif #pts < 4 then msg, c = ("%d of 4 hosts running"):format(#pts), colors.orange
    elseif gps.flat(pts) then msg, c = "Move one host at least 4 blocks up or down", colors.orange
    else msg, c = ("Network ready, %d hosts"):format(#pts), colors.lime end
    while y < h - 2 do line("") end
    line(msg, c)
    line("C show code   S set up again   Ctrl+T stop", colors.gray)
  end

  term.clear()
  parallel.waitForAny(function()                                -- beacons, all hosts at the same moment
    while true do
      sleep((gps.SLOT - util.now() % gps.SLOT) / 1000)
      if modem then
        util.call(modem, "transmit", rx.channel, rx.channel, gps.beacon(rx.keys, os.getComputerID(), cfg.x, cfg.y, cfg.z))
        sent = sent + 1
      end
    end
  end, function()
    while true do
      local _, side, ch, _, msg, dist = os.pullEvent("modem_message")
      if side == modem and ch == rx.channel then rx.receive(msg, dist) end
    end
  end, function()
    while true do draw() sleep(1) end
  end, function()
    while true do
      local e, k = os.pullEvent()
      if e == "key" and k == keys.c then showCode = not showCode draw()
      elseif e == "key_up" and k == keys.s then again = true return          -- key_up: no stray "s" in the prompt
      elseif e == "peripheral" or e == "peripheral_detach" then
        modem = comms.findModem()
        if modem then util.call(modem, "open", rx.channel) end
      end
    end
  end)
  return again
end

while serve() do cfg = setup(cfg) end
