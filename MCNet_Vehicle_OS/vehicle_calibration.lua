-- Setup and calibration. Every step can be run again on its own.
package.path = "/mcnet/modules/?.lua;" .. package.path
local util = require("util")
local config = require("config")
local hardware = require("hardware")
local auth = require("authentication")
local poseLib = require("pose")
local drivingLib = require("driving")
local comms = require("communications")
local gpsLib = require("private_gps")
local autocal = require("autocal")

local cfg = config.load()
local found = hardware.discover()
hardware.assign(cfg, found)
if not cfg.code then cfg.code = auth.newCode() end

local function head(t)
  term.clear() term.setCursorPos(1, 1)
  if term.isColor() then term.setTextColor(colors.lime) end
  print(t)
  term.setTextColor(colors.white)
  print("")
end
local function ask(q, default)
  write(q .. (default ~= nil and " [" .. tostring(default) .. "]" or "") .. ": ")
  local v = read()
  if v == "" then return default end
  return v
end
local function askNum(q, default)
  while true do
    local v = tonumber(ask(q, default))
    if v then return v end
    print("Please type a number.")
  end
end
local function yes(q, default)
  while true do
    local v = ask(q .. " (y/n)", default and "y" or "n"):lower():sub(1, 1)
    if v == "y" then return true elseif v == "n" then return false end
  end
end
local function wait() print("") write("Press Enter") read() end
local function save() config.save(cfg) end
local function layout() return hardware.layout(cfg.hw.wheels, cfg.forward) end
local function brakes(v)
  local jobs = {}
  for _, w in ipairs(cfg.hw.wheels) do jobs[#jobs + 1] = function() util.call(w, "setBrake", v) end end
  util.all(jobs)
end

brakes(1)                              -- a running engine must not move the vehicle
local steps = {}

local function hardwareStep()
  head("1. Hardware")
  found = hardware.discover()
  hardware.assign(cfg, found)
  local hw = cfg.hw
  local function row(label, v, need)
    print(("%-18s %s"):format(label, v and tostring(v) or (need and "MISSING - " .. need or "not fitted (optional)")))
  end
  row("Wireless modem", hw.modem, "needed for HQ")
  row("Wheels", #hw.wheels > 0 and #hw.wheels, "cable the wheel mounts")
  row("Relays", #hw.relays > 0 and #hw.relays, "cable the relays")
  row("Navigation Table", hw.nav, "needed for automatic driving")
  row("Engine", hw.engine, "needed for fuel control")
  row("Fuel tanks", #hw.tanks > 0 and table.concat(hw.tanks, ","))
  row("Optical Sensors", #found.optical > 0 and #found.optical)
  row("Physics Assembler", hw.assembler)
  row("Cannon mount", hw.cannon)
  row("Ammo hopper", hw.feeder)
  row("Player Detector", hw.detector)
  print("")
  print("Missing blocks: right-click their wired modem until it turns red, then run this step again.")
  save()
  return #hw.wheels > 0
end

local function frontStep()
  head("2. Which way is the front?")
  local guess, unsure = hardware.guessForward(cfg.hw.wheels, cfg.hw.cannon)
  print("From the wheels and cannon, the front faces " .. guess .. " inside the vehicle" .. (unsure and " (not certain)." or "."))
  print("This is how the vehicle faced when it was built: -x west, +x east, -z north, +z south.")
  print("")
  while true do
    local v = ask("Front", guess)
    if hardware.axes[v] then cfg.forward = v break end
    print("Type -x, +x, -z or +z")
  end
  save()
  print("")
  for _, w in ipairs(layout()) do print(("%-14s %s"):format(w.label, w.name)) end
  return true
end

-- With the brakes on, flip each relay output and watch which wheel shafts
-- change direction. The vehicle does not move.
local function gearStep()
  head("3. Wheels and direction relays")
  local list = layout()
  if #list == 0 then print("No wheels found. Run step 1.") return false end
  brakes(1)
  print("Start the engine. The brakes are on and stay on.")
  print("")
  local function signs()
    local r = {}
    for _, w in ipairs(list) do r[w.name] = util.sign(util.call(w.name, "getSpeed") or 0) end
    return r
  end
  local s = signs()
  while true do
    local stopped = {}
    for _, w in ipairs(list) do if s[w.name] == 0 then stopped[#stopped + 1] = w.label end end
    if #stopped == 0 then break end
    print("Not turning: " .. table.concat(stopped, ", "))
    if not yes("Check again?", true) then return false end
    s = signs()
  end
  local want = drivingLib.forwardSign[cfg.forward]
  local gears, mapped = {}, {}
  local sides = { "front", "right", "left", "back", "top", "bottom" }
  for _, relay in ipairs(cfg.hw.relays) do
    write(relay .. ": ")
    local before = {}
    for _, side in ipairs(sides) do
      before[side] = util.call(relay, "getOutput", side) or false
      util.call(relay, "setOutput", side, false)
    end
    sleep(0.6)
    local any
    for _, side in ipairs(sides) do
      local off = signs()
      util.call(relay, "setOutput", side, true)
      sleep(0.6)
      local on = signs()
      util.call(relay, "setOutput", side, false)
      sleep(0.6)
      local wheels = {}
      for _, w in ipairs(list) do
        if on[w.name] ~= 0 and on[w.name] == -off[w.name] and not mapped[w.name] then
          wheels[w.name] = on[w.name] == want
          mapped[w.name] = true
          write(w.label .. " (" .. side .. ") ")
        end
      end
      if next(wheels) then gears[#gears + 1] = { relay = relay, side = side, wheels = wheels } any = true break end
    end
    print(any and "" or "no wheel")
    if not any then for side, v in pairs(before) do if v then util.call(relay, "setOutput", side, true) end end end
  end
  print("")
  local missing = {}
  for _, w in ipairs(list) do if not mapped[w.name] then missing[#missing + 1] = w.label end end
  if #missing > 0 then
    print("No relay found for: " .. table.concat(missing, ", "))
    print("Check that each relay touches its gearshift. Nothing was saved.")
    return false
  end
  cfg.gears = gears
  save()
  print("All " .. #list .. " wheels matched and saved.")
  return true
end

local function steerStep()
  head("4. Steering")
  local list = layout()
  brakes(1)
  cfg.invertSteer = {}
  local d = drivingLib.new(cfg, list)
  local v = d.steering(0.8)
  for _, w in ipairs(list) do util.call(w.name, "setSteering", v[w.name]) end
  print("The wheels are now set for a RIGHT turn.")
  print("Looking from above, front wheels should point right and rear wheels left.")
  local ok = yes("Is that correct?", true)
  if not ok then
    print("")
    for _, w in ipairs(list) do
      if math.abs(v[w.name]) > 0.05 then
        for _, o in ipairs(list) do util.call(o.name, "setSteering", 0) end
        util.call(w.name, "setSteering", v[w.name])
        sleep(0.5)
        local dir = w.f > 0 and "right" or "left"
        if not yes(w.label .. " wheel points " .. dir .. "?", true) then cfg.invertSteer[w.name] = true end
      end
    end
  end
  for _, w in ipairs(list) do util.call(w.name, "setSteering", 0) end
  save()
  print("Saved.")
  return true
end

-- Private GPS code. optional: may be left out to use ordinary GPS hosts.
local function askGpsCode(optional)
  print("Private GPS code" .. (optional and ". Enter: " .. (cfg.gpsCode and "keep it. Type none for public GPS" or "use public GPS") or ", shown by your GPS hosts (press C there)") .. ".")
  while true do
    write("GPS code" .. (cfg.gpsCode and " [keep]" or "") .. ": ")
    local s = read()
    if s == "" and (cfg.gpsCode or optional) then return end
    if optional and s:lower() == "none" then cfg.gpsCode = nil return end
    local ok, why = auth.cleanCode(s)
    if ok then cfg.gpsCode = s return end
    print(why)
  end
end

-- Automatic calibration: drives a few blocks, turns around both ways in small
-- steps, and works out every position setting from the private GPS. It works on
-- a copy of the settings, so stopping at any point changes nothing.
local function autoStep()
  head("Automatic calibration")
  local d0 = drivingLib.new(cfg, layout())
  local ok, why = d0.ready()
  if not ok then print(why) print("Run steps 1 to 3 first.") return false end
  if not cfg.hw.nav then print("No Navigation Table. It is needed for the heading.") return false end
  local modem = comms.findModem(cfg.hw.modem)
  if not modem then print("No wireless modem.") return false end
  askGpsCode(false)
  save()

  local rx = gpsLib.newReceiver(cfg.gpsCode, poseLib.solveGps)
  print("Listening to your GPS hosts...")
  local x, y = gpsLib.once(rx, modem, 4)
  if not x then
    print("No position: " .. tostring(y))
    print("Check that the hosts are running and use the same code.")
    return false
  end
  print(("Hearing %d hosts."):format(rx.heard))

  local cal = util.copy(cfg)
  local meta = util.call(cfg.hw.nav, "hasTarget") and util.call(cfg.hw.nav, "getTargetMetadata")
  local compass = type(meta) == "table" and meta.kind == "lodestone"
  local stoneY = cfg.lodestone and cfg.lodestone.y
  if compass and not stoneY then stoneY = askNum("Y of the lodestone block") end
  print("")
  print("The vehicle now drives ITSELF for about 2 minutes: a few blocks forward, a turn, then round and round on the spot.")

  local pose, d = poseLib.new(cal), drivingLib.new(cal, layout())
  local g, aborted, mode = {}, false, d.canSpin and "spin" or "circle"
  local right, left, all, flipped = {}, {}, {}, false
  local function confirm()
    print(("It needs LEVEL ground, clear for %d blocks all around. Keep people away and the engine on."):format(mode == "spin" and 25 or 40))
    print("Press any key to stop it.")
    return yes("Start?", false)
  end
  if not confirm() then return false end
  local function fail(t) error("CAL " .. t, 0) end

  local function work()
    local function fixAfter(t)
      local t0 = util.now()
      while not g.t or g.t <= t do
        if util.now() - t0 > 5000 then fail("Lost the GPS: " .. (rx.why or "no fix")) end
        d.step(0, 0.05) sleep(0.05)
      end
    end
    fixAfter(0)
    local home = { x = g.x, z = g.z }
    -- Power rises slowly until the vehicle moves. Ends when done() or after limit seconds.
    local function move(command, done, limit)
      local t0 = util.now()
      while true do
        pose.update()
        if not pose.attitude then fail("Lost the Navigation Table") end
        if math.abs(pose.pitch) > 10 or math.abs(pose.roll) > 10 then fail("The ground is not level") end
        if util.now() - g.t > 2500 then fail("Lost the GPS: " .. (rx.why or "no fix")) end
        if math.sqrt((g.x - home.x) ^ 2 + (g.z - home.z) ^ 2) > (mode == "spin" and 16 or 31) then fail("It moved too far from the start") end
        if done() then return end
        local s = (util.now() - t0) / 1000
        if s > limit then return end
        command(math.min(1, 0.35 + 0.12 * math.max(0, s - 1)))
        d.step(nil, 0.05)
        sleep(0.05)
      end
    end
    local function turn(command, degrees, limit)
      local last, sum
      move(command, function()
        sum = (sum or 0) + (last and util.wrapDeg(pose.heading - last) or 0)
        last = pose.heading
        return math.abs(sum) >= degrees
      end, limit)
      d.park() d.step(0, 0.05)
      return sum
    end
    local function rest() d.park() fixAfter(util.now() + 1200) end
    local function sample()
      rest()
      pose.update()
      local s = { f = pose.fwd, r = pose.right, u = pose.up, m = { g.x, g.y, g.z } }
      if compass then
        local nav = cal.hw.nav
        local dist, dy, angle = util.call(nav, "getDistanceToTarget"), util.call(nav, "getVerticalOffsetToTarget"), util.call(nav, "getRelativeAngle")
        if dist and dy and angle then
          local a, b, c = poseLib.lodestoneFix(pose.q, angle, dist, dy, { x = 0, y = 0, z = 0 })
          if a then s.w = { a, b, c } end
        end
        if not s.w then compass = false end
      end
      return s
    end

    print("Driving forward...")
    local a = { g.x, g.z }
    move(function(p) d.set(p, 0) end, function() return math.sqrt((g.x - a[1]) ^ 2 + (g.z - a[2]) ^ 2) >= 3 end, 10)
    rest()
    pose.update()
    local along = (g.x - a[1]) * pose.fwd[1] + (g.z - a[2]) * pose.fwd[3]
    if along < -1 then fail("It went BACKWARD. Run steps 2 and 3 again") end
    if along < 1 then fail("It barely moved. Check engine power and tires") end

    print("Checking the steering...")
    local sum = turn(function(p) d.set(p, 1) end, 20, 12)
    if math.abs(sum) < 8 then fail("Steering did not turn it. Run step 4") end
    if sum < 0 then
      flipped = true
      for _, w in ipairs(layout()) do cal.invertSteer[w.name] = not cal.invertSteer[w.name] or nil end
    end
    rest()

    local function legs(dir, list)
      print("Turning " .. (dir > 0 and "right" or "left") .. "...")
      for i = 1, 9 do
        local function command(p) if mode == "spin" then d.spin(p * dir) else d.set(p, dir) end end
        local got = turn(command, 40, 9)
        if math.abs(got) < 15 then
          if mode == "spin" and i == 1 and dir > 0 then error("CIRCLES", 0) end
          fail("It stopped turning")
        end
        if got * dir < 0 then fail("It turned the WRONG way. Run steps 2 and 3 again") end
        list[i] = sample()
        all[#all + 1] = list[i]
      end
    end
    legs(1, right)
    legs(-1, left)
  end

  local function attempt()
    local done, err = pcall(parallel.waitForAny,
      function() os.pullEvent("key") aborted = true end,
      function() gpsLib.listen(rx, modem, function(a, b, c, t) g.x, g.y, g.z, g.t = a, b, c, t end, g) end, work)
    d.slam()
    return done, err
  end
  local done, err = attempt()
  if not done and err == "CIRCLES" then
    print("")
    print("It cannot turn on the spot, so it has to drive in circles.")
    mode = "circle"
    if not confirm() then print("Nothing was changed.") return false end
    g.t = nil                                                  -- old fix: wait for a new one
    done, err = attempt()
  end
  if not done then
    local text = tostring(err):match("^CAL (.*)")
    if not text then error(err, 0) end
    print("") print(text .. ".") print("Nothing was changed.")
    return false
  end
  if aborted then print("Stopped by you. Nothing was changed.") return false end

  -- Work it out
  local wheels = layout()
  local m, bad = autocal.modem(right, left)
  if not m then print("Could not measure: " .. bad .. ".") return false end
  if m.rms > 1 then
    print(("The turns were too uneven (%.1f blocks). Try again on flatter ground."):format(m.rms))
    return false
  end
  local off
  if compass then
    local c = autocal.lodestone(all)
    local lx, lz = c and math.floor(c.x), c and math.floor(c.z)
    if not c or c.rms > 0.5 or math.abs(c.x - lx - 0.5) > 0.3 or math.abs(c.z - lz - 0.5) > 0.3 then
      print("The lodestone and the GPS do not fit together. Check the host coordinates. Nothing was changed.")
      return false
    end
    local u = c.y - (stoneY + 0.5)
    if math.abs(u) > 8 then
      print(("The lodestone Y of %.0f cannot be right: it should be near %.0f. Correct it in step 5."):format(stoneY, c.y - 0.5))
      return false
    end
    local f, r
    f, r, off = autocal.snap(m.f - c.f, m.r - c.r, wheels)
    for _, s in ipairs(cal.sensors) do                         -- these were measured from the table
      s.f, s.r = s.f + f - cal.navOffset.f, s.r + r - cal.navOffset.r
    end
    cal.lodestone = { x = lx, y = stoneY, z = lz }
    cal.navOffset = { f = f, u = 0, r = r }
    cal.modemOffset = { f = f + c.f, u = u, r = r + c.r }
    cal.positionSource = "auto"
  else
    -- A modem measures from a block corner, half a block off the grid.
    local f, r
    f, r, off = autocal.snap(m.f + 0.5, m.r + 0.5, wheels)
    cal.modemOffset = { f = f - 0.5, u = cal.modemOffset.u, r = r - 0.5 }
    cal.positionSource = "gps"
  end
  -- Ground is a whole number; sensors or the last setting tell which one.
  local guess, n = 0, 0
  for _, s in ipairs(cal.sensors) do if s.dir == "down" and s.base then guess, n = guess + s.base - s.u, n + 1 end end
  guess = n > 0 and guess / n or cal.tableHeight
  pose = poseLib.new(cal)
  pose.setGps(g.x, g.y, g.z)
  pose.update()
  if not pose.ok then print("No position afterwards: " .. pose.reason) return false end
  local ground = util.round(pose.y - guess)
  cal.tableHeight = pose.y - ground

  head("Measured")
  local function place(label, o)
    print(("%-10s %.1f %s, %.1f %s"):format(label, math.abs(o.f), o.f < 0 and "behind" or "ahead", math.abs(o.r), o.r < 0 and "left" or "right"))
  end
  if compass then
    local l, old = cal.lodestone, cfg.lodestone
    print(("Lodestone  %d, %d, %d"):format(l.x, l.y, l.z))
    if old and (old.x ~= l.x or old.z ~= l.z) then print(("           (was set to %s, %s, %s)"):format(tostring(old.x), tostring(old.y), tostring(old.z))) end
    place("Table", cal.navOffset)
  end
  place("Modem", cal.modemOffset)
  print(("Ground     block Y %d, table %.1f above it"):format(ground - 1, cal.tableHeight))
  print("Steering   " .. (flipped and "was reversed, corrected" or "correct"))
  print(("Vehicle    %.1f, %.1f, %.1f"):format(pose.x, pose.y, pose.z))
  print("Distances are from the centre of the wheels.")
  if off > 0.35 then
    if term.isColor() then term.setTextColor(colors.orange) end
    print(("Not certain: %.1f blocks off the grid. Compare the table or modem with the vehicle."):format(off))
    term.setTextColor(colors.white)
  end
  print("")
  if not yes("Save this?", true) then print("Nothing was changed.") return false end
  for _, k in ipairs { "lodestone", "navOffset", "modemOffset", "sensors", "positionSource", "tableHeight", "invertSteer" } do cfg[k] = cal[k] end
  cfg.done = cfg.done or {}
  cfg.done[5] = true
  save()
  print("Saved. Step 7 measures speed and braking.")
  return true
end

local function positionStep()
  head("5. Position")
  local nav = cfg.hw.nav
  if not nav then
    print("No Navigation Table. Manual driving still works; automatic driving needs one.")
    return false
  end
  print("1  Lodestone compass in the Navigation Table (recommended)")
  print("2  GPS hosts")
  print("3  Both: lodestone first, GPS as backup")
  print("4  Automatic, with your private GPS hosts")
  local c = ask("Choose", cfg.positionSource == "gps" and "2" or (cfg.positionSource == "lodestone" and "1" or "3"))
  if c == "4" then return autoStep() end
  cfg.positionSource = c == "1" and "lodestone" or (c == "2" and "gps" or "auto")
  if cfg.positionSource ~= "gps" then
    print("")
    print("Coordinates of the lodestone BLOCK (look at it, F3, 'Targeted Block'):")
    local l = cfg.lodestone or {}
    cfg.lodestone = { x = askNum("X", l.x), y = askNum("Y", l.y), z = askNum("Z", l.z) }
  end
  print("")
  print("Navigation Table position, in blocks from the centre of the wheels:")
  local o = cfg.navOffset
  o.f, o.r, o.u = askNum("Blocks toward the front", o.f), askNum("Blocks toward the right", o.r), 0
  if cfg.positionSource ~= "lodestone" then
    print("Wireless modem position, from the centre of the wheels:")
    local m = cfg.modemOffset
    m.f, m.r = askNum("Blocks toward the front", m.f), askNum("Blocks toward the right", m.r)
    m.u = askNum("Blocks above the Navigation Table", m.u)
    askGpsCode(true)
  end
  save()

  local pose = poseLib.new(cfg)
  local modem = comms.findModem(cfg.hw.modem)
  local function read1()
    if modem and cfg.gpsCode and cfg.positionSource ~= "lodestone" then
      local x, y, z, t = gpsLib.once(gpsLib.newReceiver(cfg.gpsCode, poseLib.solveGps), modem)
      if x then pose.setGps(x, y, z, t) else print("GPS: " .. y) end
    elseif modem and cfg.positionSource ~= "lodestone" then
      util.call(modem, "open", 65534)
      util.call(modem, "transmit", 65534, 65534, "PING")
      local fixes, t = {}, os.startTimer(0.6)
      while true do
        local e, a, ch, _, msg, dist = os.pullEvent()
        if e == "timer" and a == t then break end
        if e == "modem_message" and ch == 65534 and dist and type(msg) == "table" and #msg == 3 then
          fixes[#fixes + 1] = { msg[1], msg[2], msg[3], dist }
        end
      end
      local x, y, z = poseLib.solveGps(fixes)
      if x then pose.setGps(x, y, z) else print("GPS: " .. y) end
    end
    pose.update()
  end
  print("")
  read1()
  if not pose.ok then print("No position: " .. pose.reason) return false end
  print(("Vehicle centre %.1f, %.1f, %.1f from %s"):format(pose.x, pose.y, pose.z, pose.source))
  local names = { "north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west" }
  print(("Front points %s (%.0f)"):format(names[math.floor(pose.heading / 45 + 0.5) % 8 + 1], pose.heading))
  print("Compare with F3 standing at the middle of the vehicle.")
  if not yes("Is that right within 2 blocks?", true) then
    print("Check the lodestone coordinates, that the compass was used on THAT lodestone, and the offsets.")
    return false
  end
  print("")
  local gy = askNum("Y of the ground BLOCK the wheels stand on")
  cfg.tableHeight = pose.y - (gy + 1)
  if cfg.tableHeight < 0 or cfg.tableHeight > 12 then
    print("That puts the table " .. cfg.tableHeight .. " blocks above ground, which cannot be right.")
    cfg.tableHeight = 2.5
    save()
    return false
  end
  save()
  print("Saved.")
  return true
end

local function sensorStep()
  head("6. Optical Sensors")
  found = hardware.discover()
  if #found.optical == 0 then
    print("None connected. Without one front and two down sensors the vehicle only drives itself over surveyed ground.")
    cfg.sensors = {}
    save()
    return true
  end
  print("Park on LEVEL ground with nothing within 15 blocks in front.")
  print("Offsets are blocks from the Navigation Table.")
  local old = {}
  for _, s in ipairs(cfg.sensors) do old[s.name] = s end
  local list = {}
  local top = 0
  for _, w in ipairs(layout()) do top = math.max(top, w.f) end
  for _, name in ipairs(found.optical) do
    util.call(name, "setRange", 15)
    sleep(0.3)
    local hit, dist = util.call(name, "hasHit"), util.call(name, "getDistance") or 0
    print("")
    print(("%s sees %s at %.1f"):format(name, hit and util.call(name, "getBlock") or "nothing", dist))
    local o = old[name]
    local d = ask("Points (front, rear, down, skip)", o and o.dir or (hit and dist < 8 and "down" or "front"))
    if d == "front" or d == "rear" or d == "down" then
      local s = { name = name, dir = d }
      s.f = askNum("Blocks toward the front", o and o.f - cfg.navOffset.f) + cfg.navOffset.f
      s.r = askNum("Blocks toward the right", o and o.r - cfg.navOffset.r) + cfg.navOffset.r
      s.u = askNum("Blocks above the table (negative = below)", o and o.u or 0)
      if d == "front" then s.noseGap = math.max(0, askNum("Blocks the hull or barrel sticks out past it", o and o.noseGap or 0)) end
      if d == "down" then
        if not hit then print("It does not see the ground. Skipped.") s = nil
        else s.base = dist end
      end
      list[#list + 1] = s
    end
  end
  cfg.sensors = list
  save()
  local n = { front = 0, down = 0, rear = 0 }
  for _, s in ipairs(list) do n[s.dir] = n[s.dir] + 1 end
  print("Saved " .. #list .. " sensors.")
  if n.front < 1 or n.down < 2 then print("Unsurveyed ground stays off limits: that needs 1 front and 2 down sensors, one at each front corner.") end
  return true
end

local function driveStep()
  head("7. Drive test (optional)")
  local pose = poseLib.new(cfg)
  local d = drivingLib.new(cfg, layout())
  local ok, why = d.ready()
  if not ok then print(why) return false end
  local modem, rx = comms.findModem(cfg.hw.modem), nil
  if modem and cfg.gpsCode and cfg.positionSource ~= "lodestone" then
    rx = gpsLib.newReceiver(cfg.gpsCode, poseLib.solveGps)
    local x, y, z, t = gpsLib.once(rx, modem)
    if x then pose.setGps(x, y, z, t) end
  end
  pose.update()
  if not pose.ok then print("Needs a position: " .. pose.reason) return false end
  if pose.source ~= "lodestone" and not rx then print("This test needs the lodestone or private GPS.") return false end
  print("The vehicle drives FORWARD about 25 blocks, then stops. Clear the way.")
  print("Press any key during the test to stop.")
  if not yes("Start?", false) then return false end
  if rx then                                                   -- the first fix is old by now
    local x, y, z, t = gpsLib.once(rx, modem)
    if x then pose.setGps(x, y, z, t) end
  end
  pose.update()
  if not pose.ok then print("Lost position: " .. pose.reason) return false end
  local x0, z0, h0, top, stopAt, x1, z1, v1 = pose.x, pose.z, pose.fwd, 0, nil, nil, nil, nil
  local aborted
  parallel.waitForAny(function() os.pullEvent("key") aborted = true end, function()
    if rx then gpsLib.listen(rx, modem, pose.setGps, pose) end
    while true do os.pullEvent("mcnet_never") end
  end, function()
    local t0 = util.now()
    while true do
      pose.update()
      local along = pose.ok and (pose.x - x0) * h0[1] + (pose.z - z0) * h0[3] or 0
      top = math.max(top, pose.speed or 0)
      if not stopAt and (along > 18 or along < -3 or util.now() - t0 > 8000 or not pose.ok) then
        stopAt, x1, z1, v1 = util.now(), pose.x, pose.z, pose.speed or 0
      end
      d.set(stopAt and 0 or 1, 0)
      d.step(pose.speed, 0.05)
      if stopAt and util.now() - stopAt > 3000 then break end
      sleep(0.05)
    end
  end)
  d.slam()
  pose.update()
  if aborted then print("Stopped by you. Nothing saved.") return false end
  if not pose.ok or not x1 then print("Lost position during the test.") return false end
  local along = (pose.x - x0) * h0[1] + (pose.z - z0) * h0[3]
  local slide = math.sqrt((pose.x - x1) ^ 2 + (pose.z - z1) ^ 2)
  print(("Moved %.1f blocks, top speed %.1f, stopped in %.1f"):format(along, top, slide))
  if along < -1 then print("It went BACKWARD. Run steps 2 and 3 again.") return false end
  if along < 3 then print("It barely moved. Check engine power and tires.") return false end
  cfg.topSpeed = math.max(1, top)
  if v1 > 1 and slide > 0.3 then cfg.nav.decel = util.clamp(v1 * v1 / (2 * slide) * 0.7, 0.5, 8) end
  cfg.nav.cruise = util.clamp(top * 0.65, 1, 8)
  save()
  print("Saved speed and braking.")
  return true
end

local function identityStep()
  head("8. Name and headquarters")
  cfg.name = tostring(ask("Vehicle name", cfg.name)):sub(1, 20)
  if yes("Make a new pairing code? The old one stops working", false) then cfg.code = auth.newCode() end
  save()
  print("")
  print("Pairing code:")
  if term.isColor() then term.setTextColor(colors.yellow) end
  print(cfg.code)
  term.setTextColor(colors.white)
  print("")
  print("At headquarters choose Add vehicle and type this code. Keep it secret: whoever has it can drive the vehicle.")
  return true
end

steps = {
  { "Hardware", hardwareStep }, { "Front direction", frontStep }, { "Wheels and relays", gearStep },
  { "Steering", steerStep }, { "Position", positionStep }, { "Optical Sensors", sensorStep },
  { "Drive test (optional)", driveStep }, { "Name and pairing code", identityStep },
}

local function run(i)
  local ok, res = pcall(i == "auto" and autoStep or steps[i][2])
  brakes(1)
  if not ok then
    if tostring(res):find("Terminated", 1, true) then error(res, 0) end
    printError(res)
  end
  cfg.done = cfg.done or {}
  cfg.done[i] = ok and res and true or false
  save()
  wait()
  return cfg.done[i]
end

if ({ ... })[1] == "first" then
  for i = 1, #steps do if i ~= 7 then run(i) end end
end
while true do
  head("Vehicle calibration")
  for i, s in ipairs(steps) do
    print(("%.0f  %-24s %s"):format(i, s[1], cfg.done and cfg.done[i] and "done" or "-"))
  end
  print(("A  %-24s %s"):format("Automatic calibration", cfg.done and cfg.done.auto and "done" or "-"))
  print("Q  Finish")
  print("")
  local c = ask("Choose")
  if c and c:lower() == "q" then break end
  if c and c:lower() == "a" then run("auto") end
  if steps[tonumber(c)] then run(tonumber(c)) end
end
term.clear() term.setCursorPos(1, 1)
print("Type reboot to start Vehicle OS.")
