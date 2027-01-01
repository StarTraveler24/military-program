-- MCNet Vehicle OS: runs on the vehicle's Advanced Computer.
-- Boots parked with the brakes on and never resumes movement by itself.
package.path = "/mcnet/modules/?.lua;" .. package.path
local util = require("util")
local store = require("persistence")
local config = require("config")
local hardware = require("hardware")
local auth = require("authentication")
local comms = require("communications")
local poseLib = require("pose")
local privateGps = require("private_gps")
local drivingLib = require("driving")
local navLib = require("navigation")
local terrainLib = require("terrain_mapping")
local sensorLib = require("sensors")
local fuelLib = require("fuel_management")
local equipLib = require("equipment")
local diagLib = require("diagnostics")
local stateLib = require("state")

local cfg = config.load()
local diag = diagLib.new()

-- Brakes first. Everything else can wait.
do
  local jobs = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.hasType(n, "wheel_mount") then jobs[#jobs + 1] = function() util.call(n, "setBrake", 1) end end
  end
  util.all(jobs)
end

local found = hardware.discover()
hardware.assign(cfg, found)
if not cfg.code then cfg.code = auth.newCode() end
config.save(cfg)

local layout = hardware.layout(cfg.hw.wheels, cfg.forward)
local pose = poseLib.new(cfg)
local map = terrainLib.new("map")
local sensors = sensorLib.new(cfg, pose, map)
local driving = drivingLib.new(cfg, layout)
local fuel = fuelLib.new(cfg, diag.log)
local equip = equipLib.new(cfg, diag.log)

local work = {}                                   -- slow jobs, run outside the radio thread
local slam = true
local drv = { t = 0, s = 0, p = 0, at = 0 }       -- latest manual input
local paused, wheels, others = nil, {}, {}
local assembled, mapSync = nil, { ready = true, at = 0, asked = {} }
local localManual = false
local cannotMove

local function defer(fn) work[#work + 1] = fn os.queueEvent("mcnet_work") end

local nav = navLib.new {
  cfg = cfg, pose = pose, map = map, driving = driving, sensors = sensors, log = diag.log,
  mapReady = function() return mapSync.ready or util.now() - mapSync.at > 25000 end,
}

local link, st
st = stateLib.new(function(new, old, why)
  diag.log(old .. " -> " .. new .. (why and " (" .. why .. ")" or ""))
  drv.t, drv.s, drv.p, drv.at = 0, 0, 0, 0
  if not stateLib.MOVING[new] then driving.park() end
  if new ~= "MANUAL" then localManual = false end
  if stateLib.AUTO[new] or new == "EMERGENCY_STOP" or new == "MAINTENANCE" then
    if equip.armed or new == "EMERGENCY_STOP" then equip.armed = false defer(function() equip.safe(true) end) end
  end
  defer(function() store.save("alive.dat", { t = util.now(), st = st.name }) end)
  if new == "EMERGENCY_STOP" then
    slam = true
    nav.cancel()
    paused = nil
  elseif new == "PARKED" or new == "MANUAL" then
    nav.cancel()
    paused = nil
  elseif new == "PAUSED" then
    nav.hold()
  end
  os.queueEvent("mcnet_state")
end)

local function pause(why)
  if not st.moving() then return end
  paused = nav.mission and nav.mission.state or nil
  st.to("PAUSED", why)
end

-- Reasons the vehicle must not start moving. auto = without a driver.
function cannotMove(auto)
  if st.name == "EMERGENCY_STOP" then return "emergency stop is active: clear it first" end
  if st.name == "MAINTENANCE" then return "in maintenance mode" end
  local ok, why = driving.ready()
  if not ok then return why end
  for _, a in ipairs(diag.list()) do if a.level == "crit" then return a.msg end end
  if assembled == false then return "vehicle is not assembled" end
  if fuel.empty then return "no fuel" end
  if auto then
    if not pose.ok then return "position unknown: " .. pose.reason end
    if link.age() > cfg.linkTimeout then return "no headquarters link" end
    if fuel.low then return "fuel is at reserve" end
  end
end

local function askMap(force)
  if not pose.ok then return end
  local tx, tz = math.floor(pose.x / 16), math.floor(pose.z / 16)
  local k = tx .. "," .. tz
  local now = util.now()
  if force or not mapSync.asked[k] or now - mapSync.asked[k] > 600000 then
    mapSync.asked[k] = now
    link.send("mreq", { x = tx, z = tz, r = 5 })
    return true
  end
end

local function mission(state, points, loop)
  local why = cannotMove(true)
  if why then return false, why end
  if type(points) ~= "table" or #points == 0 or #points > 64 then return false, "no waypoints" end
  local clean = {}
  for i, p in ipairs(points) do
    if type(p) ~= "table" or type(p.x) ~= "number" or type(p.z) ~= "number"
      or math.abs(p.x) > 3e7 or math.abs(p.z) > 3e7 then return false, "bad waypoint " .. i end
    clean[i] = { x = p.x, z = p.z }
  end
  local ok, err = st.to(state, "ordered")
  if not ok then return false, err end
  if askMap(true) then mapSync.ready, mapSync.at = false, util.now() end
  nav.start { points = clean, loop = loop, state = state }
  return true, #clean .. " waypoint" .. (#clean == 1 and "" or "s")
end

local function goHome(why)
  if not cfg.home then return false, "no home set" end
  local reserve = fuel.low
  fuel.low = false                      -- reserve fuel exists for exactly this trip
  local ok, err = mission("RETURN_TO_BASE", { cfg.home })
  fuel.low = reserve
  if ok and why then st.why = why end
  return ok, err
end

-- Commands from headquarters. "slow" ones touch peripherals that take a tick.
local fast, slow = {}, {}
function fast.estop(a) st.estop(type(a) == "string" and a or "headquarters") return true end
function fast.clear() return st.clear("cleared by headquarters") end
function fast.park() return st.to("PARKED", "headquarters") end
function fast.pause() if not st.moving() then return false, "not moving" end pause("headquarters") return true end
function fast.manual()
  local why = cannotMove(false)
  if why then return false, why end
  return st.to("MANUAL", "headquarters")
end
function fast.go(a) return mission("NAVIGATE", a and a.points) end
function fast.patrol(a) return mission("PATROL", a and a.points, true) end
function fast.home() return goHome() end
function fast.resume()
  if st.name ~= "PAUSED" then return false, "not paused" end
  if not paused or not nav.mission then return false, "nothing to resume" end
  local why = cannotMove(true)
  if why then return false, why end
  local ok, err = st.to(paused, "resumed")
  if ok then nav.resume() end
  return ok, err
end
function fast.maint(on)
  if on then return st.to("MAINTENANCE", "headquarters") end
  return st.to("PARKED", "maintenance finished")
end
function fast.sethome(a)
  if a and type(a.x) == "number" and type(a.z) == "number" then cfg.home = { x = a.x, z = a.z }
  elseif pose.ok then cfg.home = { x = util.round(pose.x), z = util.round(pose.z) }
  else return false, "position unknown" end
  config.save(cfg)
  return true, ("home %.0f, %.0f"):format(cfg.home.x, cfg.home.z)
end
function fast.set(a)
  if type(a) ~= "table" or type(a.k) ~= "string" then return false, "bad request" end
  local ok, err = config.set(cfg, a.k, a.v)
  if ok then config.save(cfg) end
  return ok, err
end
function fast.name(a)
  if type(a) ~= "string" or #a < 1 or #a > 20 then return false, "1 to 20 characters" end
  cfg.name = a
  config.save(cfg)
  return true
end
local function operatorOnly()
  if st.auto() then return "not while driving automatically" end
  if st.name == "EMERGENCY_STOP" or st.name == "MAINTENANCE" then return "locked in " .. st.name end
  if link.age() > cfg.linkTimeout then return "no headquarters link" end
end
function slow.arm(on)
  local why = on and operatorOnly()
  if why then return false, why end
  return equip.arm(on)
end
for _, k in ipairs { "aim", "fire", "assemble" } do
  slow[k] = function(a)
    local why = operatorOnly()
    if why then return false, why end
    if k == "aim" then return equip.aim(a and a.y, a and a.p) end
    return equip[k](a)
  end
end
function slow.reload(n) return equip.reload(type(n) == "number" and util.clamp(n, 1, 512) or nil) end
function slow.refuel()
  local keep = cfg.fuel.engineLow
  cfg.fuel.engineLow = cfg.fuel.engineFill - 50
  local ok, err = pcall(fuel.update, pose.speed)
  cfg.fuel.engineLow = keep
  if not ok then error(err, 0) end
  return (fuel.moved or 0) > 0 or fuel.status == "ok", fuel.status
end

local modemName = comms.findModem(cfg.hw.modem)
cfg.hw.modem = modemName
local GPS = 65534
local gpsFixes
local ownGps = cfg.gpsCode and cfg.positionSource ~= "lodestone" and privateGps.newReceiver(cfg.gpsCode, poseLib.solveGps) or nil

local function transmit(ch, reply, msg)
  if modemName then pcall(peripheral.call, modemName, "transmit", ch, reply, msg) end
end
link = comms.newLink(cfg.code, "V", transmit)

local function telemetry()
  local t = nav.target()
  return {
    id = os.getComputerID(), name = cfg.name, prof = cfg.profile, kind = "vehicle", ver = config.VERSION,
    st = st.name, why = st.why,
    pose = { ok = pose.ok, why = pose.reason, src = pose.source, x = pose.ok and util.round(pose.x * 10) / 10 or nil,
      y = pose.ok and util.round(pose.y * 10) / 10 or nil, z = pose.ok and util.round(pose.z * 10) / 10 or nil,
      h = pose.attitude and util.round(pose.heading) or nil, p = pose.attitude and util.round(pose.pitch) or nil,
      r = pose.attitude and util.round(pose.roll) or nil, v = pose.speed and util.round(pose.speed * 10) / 10 or nil },
    alarms = diag.list(), fuel = fuel.report(), eq = equip.report(),
    nav = nav.mission and { ph = nav.phase, note = nav.note, left = nav.remaining and util.round(nav.remaining),
      i = nav.mission.i, n = #nav.mission.points, x = t and t.x, z = t and t.z } or nil,
    home = cfg.home, cp = paused ~= nil, spin = driving.canSpin,
  }
end
local function details()
  local set = {}
  for k in pairs(config.remote) do set[k] = config.get(cfg, k) end
  local s = {}
  for _, e in ipairs(cfg.sensors) do
    local r = sensors.readings[e.name]
    s[#s + 1] = { n = e.name, d = e.dir, ok = r and r.ok, hit = r and r.hit, dist = r and r.dist and util.round(r.dist * 10) / 10, b = r and r.block }
  end
  local path = {}
  if nav.path then for i = 1, math.min(#nav.path, 40) do path[i] = { x = nav.path[i].x, z = nav.path[i].z } end end
  return { wheels = wheels, set = set, sensors = s, log = diag.recent, path = path, rej = link.rejected, asm = assembled,
    tiles = map.count, radius = driving.turnRadius }
end

local function onMessage(kind, b)
  if kind == "cmd" then
    local f, s = fast[b.c], slow[b.c]
    if f then
      local ok, r, info = pcall(f, b.a)
      if not ok then link.acknowledge(b.id, false, "error: " .. tostring(r)) else link.acknowledge(b.id, r, info) end
    elseif s then
      if link.busy and link.busy[b.id] then return end          -- retry of a running job
      link.busy = link.busy or {}
      link.busy[b.id] = true
      defer(function()
        local ok, r, info = pcall(s, b.a)
        link.busy[b.id] = nil
        if not ok then link.acknowledge(b.id, false, "error: " .. tostring(r)) else link.acknowledge(b.id, r, info) end
      end)
    else link.acknowledge(b.id, false, "unknown command") end
  elseif kind == "drv" then
    if st.name == "MANUAL" and not localManual and type(b) == "table" then
      drv.t, drv.s, drv.p = tonumber(b.t) or 0, tonumber(b.s) or 0, tonumber(b.p) or 0
      drv.at = util.now()
    end
  elseif kind == "hb" then
    others = type(b) == "table" and type(b.o) == "table" and b.o or {}
  elseif kind == "tile" then
    if type(b) == "table" then for _, t in ipairs(b) do map.merge(t) end end
  elseif kind == "mend" then mapSync.ready = true
  end
end

---------------------------------------------------------------- threads
local function radio()
  if not modemName then
    diag.set("modem", "no wireless or ender modem found", "warn")
    while true do os.pullEvent("mcnet_never") end
  end
  util.call(modemName, "open", link.channel)
  util.call(modemName, "open", ownGps and ownGps.channel or GPS)
  link.send("hello", { name = cfg.name })
  while true do
    local _, side, ch, _, msg, dist = os.pullEvent("modem_message")
    if side == modemName then
      if ch == link.channel then
        local kind, b = link.receive(msg)
        if kind then onMessage(kind, b) end
      elseif ownGps and ch == ownGps.channel then ownGps.receive(msg, dist)
      elseif ch == GPS and gpsFixes and dist and type(msg) == "table" and #msg == 3
        and tonumber(msg[1]) and tonumber(msg[2]) and tonumber(msg[3]) and #gpsFixes < 12 then
        gpsFixes[#gpsFixes + 1] = { tonumber(msg[1]), tonumber(msg[2]), tonumber(msg[3]), dist }
      end
    end
  end
end

local function gpsLoop()
  while ownGps do                                  -- listens only, never transmits
    local x, y, z, t = ownGps.poll(pose.ok and pose or nil)
    if x then pose.setGps(x, y, z, t) end
    pose.gpsWhy = ownGps.why
    sleep(0.1)
  end
  while true do
    if modemName and cfg.positionSource ~= "lodestone" and (cfg.positionSource == "gps" or pose.source ~= "lodestone" or not pose.ok) then
      gpsFixes = {}
      transmit(GPS, GPS, "PING")
      sleep(0.3)
      local fixes = gpsFixes
      gpsFixes = nil
      local x, y, z = poseLib.solveGps(fixes, pose.ok and pose or nil)
      if x then pose.setGps(x, y, z) end
      sleep(st.moving() and 0.2 or 2)
    else sleep(1) end
  end
end

local lostPose, driveFault
local gapFor = 0
local function safety(now)
  -- Headquarters link
  if link.lastHeard > 0 and link.age() > cfg.linkTimeout then
    diag.set("link", "headquarters link lost", "warn")
    if st.moving() and not localManual then pause("link lost") end
    if equip.armed then equip.armed = false defer(function() equip.safe(true) end) end
  elseif link.lastHeard > 0 then diag.set("link") end
  -- Wheels and relays must answer
  local bad
  for k, e in pairs(driving.faults) do bad = k .. ": " .. e break end
  if not bad then driveFault = nil
  else
    driveFault = driveFault or now
    if now - driveFault > 800 then
      diag.set("drive", "drive failure, " .. bad, "crit")
      if st.moving() then st.estop("drive failure") end
    end
  end
  if not bad and st.name ~= "EMERGENCY_STOP" then diag.set("drive") end
  if st.auto() then
    if pose.ok then lostPose = nil
    else
      lostPose = lostPose or now
      if now - lostPose > 2000 then lostPose = nil pause("lost position: " .. pose.reason) end
    end
  end
end

local function control()
  local last, tick = util.now(), 0
  while true do
    local now = util.now()
    local dt = util.clamp((now - last) / 1000, 0.01, 0.5)
    if now - last > 3000 then diag.log(("control loop stalled %.1f s (server lag or chunk paused)"):format((now - last) / 1000)) end
    last = now
    tick = tick + 1
    pose.update()
    if st.moving() or tick % 10 == 0 then sensors.update() end
    safety(now)
    if st.name == "MANUAL" then
      if now - drv.at > cfg.manualTimeout then driving.set(0, 0)
      elseif drv.p ~= 0 and driving.canSpin then driving.spin(drv.p * cfg.manualLimit)
      else
        local t = drv.t * cfg.manualLimit
        local gap = sensors.has("front") and select(1, sensors.ahead())
        if t > 0 and gap and gap < 1.5 then t = 0 end
        driving.set(t, drv.s)
      end
    elseif st.auto() then
      local r = nav.step()
      if r == "arrived" then
        st.to("PARKED", "arrived")
      elseif r == "failed" then
        pause(nav.note)
      elseif nav.phase == "backing" then
        if st.name ~= "RECOVERY" then st.to("RECOVERY", nav.note) end
      elseif st.name == "RECOVERY" then st.to(nav.mission.state, "recovered") end
    end
    if not st.moving() then driving.park() end
    if slam then slam = false driving.slam() end
    driving.step(pose.speed, dt)
    sleep(st.moving() and 0.05 or 0.25)
  end
end

local function planner()
  while true do
    nav.planStep(function() sleep(0) end)
    sleep(0.2)
  end
end

local function worker()
  while true do
    while #work > 0 do table.remove(work, 1)() end
    os.pullEvent("mcnet_work")
  end
end

local function trigger() while true do equip.tick() sleep(0.1) end end

local function reporter()
  local n = 0
  while true do
    n = n + 1
    link.tick()
    if n % (st.moving() and 2 or 4) == 0 then link.send("st", telemetry()) end
    if n % 12 == 0 then link.send("dx", details()) end
    if n % 4 == 2 and link.lastHeard > 0 and link.age() < cfg.linkTimeout then
      local t = map.takeDirty(2)
      if #t > 0 then link.send("tile", t) end
      if st.auto() then askMap() end
    end
    local timer = os.startTimer(0.25)
    repeat local e, id = os.pullEvent() until (e == "timer" and id == timer) or e == "mcnet_state"
  end
end

-- Hold automatic driving when a player stands ahead. This is the only use of
-- the Player Detector: it is never connected to the equipment.
local function lookout()
  while true do
    if st.auto() and pose.ok then
      local why
      local function check(x, y, z, label)
        local dx, dy, dz = x - pose.x, y - pose.y, z - pose.z
        local n = math.sqrt(pose.fwd[1] ^ 2 + pose.fwd[3] ^ 2)
        local f = (dx * pose.fwd[1] + dz * pose.fwd[3]) / n
        local r = (dz * pose.fwd[1] - dx * pose.fwd[3]) / n
        local aboard = f > -6 and f < 9 and math.abs(r) < 4.5 and dy > -cfg.tableHeight + 0.5
        if not aboard and f > 0 and f < cfg.nav.playerGap + 8 and math.abs(r) < 5.5 and math.abs(dy) < 6 then why = label end
      end
      for _, o in ipairs(others) do
        if type(o) == "table" and tonumber(o.x) and tonumber(o.z) then
          local d2 = (o.x - pose.x) ^ 2 + (o.z - pose.z) ^ 2
          if d2 < 22 * 22 then
            local n = math.sqrt(pose.fwd[1] ^ 2 + pose.fwd[3] ^ 2)
            if ((o.x - pose.x) * pose.fwd[1] + (o.z - pose.z) * pose.fwd[3]) / n > 4 then why = "waiting for another vehicle" end
          end
        end
      end
      if cfg.hw.detector then
        local dim = cfg.hw.environment and util.call(cfg.hw.environment, "getDimension")
        for i, name in ipairs(util.call(cfg.hw.detector, "getOnlinePlayers") or {}) do
          if i > 20 or not st.auto() then break end
          local p = util.call(cfg.hw.detector, "getPlayer", name)
          if type(p) == "table" and tonumber(p.x) and pose.ok and (not dim or not p.dimension or p.dimension == dim) then
            check(p.x, p.y or pose.y, p.z, "waiting for a player ahead")
          end
        end
      end
      sensors.block(why)
      sleep(0.5)
    else sensors.block(nil) sleep(0.5) end
  end
end

local function housekeeping()
  local n, noPower = 0, nil
  while true do
    if n % 5 == 0 then
      fuel.update(pose.speed)
      if fuel.capacityLearned then fuel.capacityLearned = nil config.save(cfg) end
      diag.set("fuel", fuel.empty and "out of fuel" or (fuel.low and "fuel at reserve (" .. fuel.percent .. "%)"
        or (fuel.status ~= "ok" and fuel.status ~= "refuelling" and "fuel: " .. fuel.status)) or nil, "warn")
      if st.name == "NAVIGATE" or st.name == "PATROL" then
        local d = cfg.home and pose.ok and math.sqrt((cfg.home.x - pose.x) ^ 2 + (cfg.home.z - pose.z) ^ 2)
        if fuel.low or (d and fuel.canReach(d) == false) then
          if not (cfg.fuel.autoReturn and cfg.home and goHome("low fuel")) then pause("low fuel") end
        end
      end
    end
    if n % 2 == 0 then
      equip.update()
      local over
      wheels, over = driving.telemetry()
      local bad, power
      for _, w in ipairs(wheels) do
        if w.fault == "no power" then power = true
        elseif w.fault and w.fault ~= "overstressed" then bad = w.label .. " wheel " .. w.fault end
      end
      if bad and bad == driving.lastBad then
        diag.set("wheel", bad, "crit")
        if st.moving() then st.estop(bad) end
      elseif not bad then diag.set("wheel") end
      driving.lastBad = bad
      diag.set("stress", over and "drivetrain overstressed" or nil, "crit")
      if over and st.moving() then pause("overstressed") end
      noPower = power and (noPower or util.now()) or nil
      diag.set("power", power and "engine is not turning the wheels" or nil, "warn")
      if noPower and util.now() - noPower > 6000 and st.auto() then pause("no engine power") end
      if pose.gap then
        gapFor = pose.gap > 3 and gapFor + 1 or 0
        diag.set("gap", gapFor >= 5 and ("lodestone and GPS are %.0f blocks apart: run automatic calibration"):format(pose.gap) or nil, "warn")
      end
      diag.set("gpshost", ownGps and ownGps.suspect and "GPS host " .. ownGps.suspect .. " has wrong coordinates" or nil, "warn")
      diag.set("pose", not pose.ok and "position: " .. pose.reason or nil, "warn")
    end
    if n % 10 == 0 then
      if cfg.hw.assembler then assembled = util.call(cfg.hw.assembler, "isAssembled") end
      if cfg.hw.assembler and assembled == false and st.moving() then st.estop("vehicle came apart") end
    end
    if n % 15 == 7 then
      if not map.flush(6) then diag.set("disk", "cannot save the map: disk full", "warn") end
      store.save("alive.dat", { t = util.now(), st = st.name })
    end
    n = n + 1
    sleep(1)
  end
end

local function watchPeripherals()
  while true do
    local e, name = os.pullEvent()
    if e == "peripheral_detach" then
      diag.log("lost " .. name)
      if driving.map[name] or name == cfg.hw.nav then
        if st.moving() then st.estop(name .. " disconnected") end
      else
        for _, g in ipairs(cfg.gears) do if g.relay == name and st.moving() then st.estop(name .. " disconnected") end end
      end
    elseif e == "peripheral" then
      diag.log("found " .. name)
      if name:find("hopper") and not cfg.hw.feeder then cfg.hw.feeder = name end
      if name == cfg.hw.modem then util.call(name, "open", link.channel) util.call(name, "open", ownGps and ownGps.channel or GPS) end
      slam = not st.moving() or slam
    end
  end
end

---------------------------------------------------------------- local screen
local function screen()
  local held, showCode = {}, false
  local function draw()
    local w, h = term.getSize()
    local color = term.isColor()
    local function line(y, text, fg)
      if y > h then return end
      term.setCursorPos(1, y)
      if color then term.setTextColor(fg or colors.lightGray) end
      term.write((text .. (" "):rep(w)):sub(1, w))
    end
    term.setCursorBlink(false)
    term.setBackgroundColor(colors.black)
    local sc = st.name == "EMERGENCY_STOP" and colors.red or (st.moving() and colors.yellow or colors.lime)
    line(1, cfg.name .. "  " .. st.name:gsub("_", " "), sc)
    line(2, st.why or "", colors.gray)
    line(3, "")
    if pose.ok then line(4, ("Position  %.0f, %.0f, %.0f  (%s)"):format(pose.x, pose.y, pose.z, pose.source))
    else line(4, "Position  " .. pose.reason, colors.orange) end
    line(5, pose.attitude and ("Heading   %.0f   speed %s"):format(pose.heading, pose.speed and ("%.1f"):format(pose.speed) or "-") or "Heading   unknown")
    line(6, ("Fuel      %.0f%%  %s"):format(fuel.percent or 0, fuel.status or ""), fuel.low and colors.orange or nil)
    line(7, "HQ link   " .. (link.lastHeard == 0 and "never connected" or (link.age() < cfg.linkTimeout and "connected" or "lost")),
      link.lastHeard > 0 and link.age() < cfg.linkTimeout and colors.lime or colors.orange)
    line(8, showCode and "Code      " .. cfg.code or "Code      hidden, press C")
    line(9, "")
    local al = diag.list()
    for i = 1, 5 do
      local a = al[i]
      line(9 + i, a and a.msg or (i == 1 and "No alarms" or ""), a and (a.level == "crit" and colors.red or colors.orange) or colors.gray)
    end
    for y = 15, h - 3 do line(y, "") end
    line(h - 2, st.name == "MANUAL" and localManual and "W A S D drive   Q E pivot   P park" or "M drive here   P park   C pairing code", colors.white)
    line(h - 1, st.name == "EMERGENCY_STOP" and "Hold still: X clears the emergency stop" or "SPACE emergency stop", colors.white)
    line(h, "Hold Ctrl+T to leave (parks the vehicle first)", colors.gray)
  end
  local function input()
    if not localManual then return end
    local function k(a, b) return (held[a] and 1 or 0) - (held[b] and 1 or 0) end
    drv.t, drv.s, drv.p, drv.at = k(keys.w, keys.s), k(keys.d, keys.a), k(keys.e, keys.q), util.now()
  end
  draw()
  local timer = os.startTimer(0.5)
  while true do
    local e, a = os.pullEvent()
    if e == "timer" and a == timer then
      input() draw()
      timer = os.startTimer(localManual and 0.25 or 0.5)
    elseif e == "key" then
      held[a] = true
      if a == keys.space then st.estop("vehicle computer")
      elseif a == keys.x and st.name == "EMERGENCY_STOP" then st.clear("cleared at the vehicle")
      elseif a == keys.p then if st.name ~= "EMERGENCY_STOP" then st.to("PARKED", "vehicle computer") end
      elseif a == keys.c then showCode = not showCode
      elseif a == keys.m and st.name ~= "MANUAL" then
        local why = cannotMove(false)
        if why then st.why = why else if st.to("MANUAL", "vehicle computer") then localManual = true held = {} end end
      end
      input() draw()
    elseif e == "key_up" then held[a] = nil input()
    elseif e == "term_resize" or e == "mcnet_state" then draw() end
  end
end

---------------------------------------------------------------- start
local function guard(name, fn, critical)
  return function()
    while true do
      local ok, err = pcall(fn)
      if not ok and tostring(err):find("Terminated", 1, true) then error("Terminated", 0) end
      diag.log(name .. " crashed: " .. tostring(err))
      diag.set("crash", name .. " restarted after an error", "warn")
      if critical then
        driving.slam()
        st.estop(name .. " error")
      end
      sleep(1)
    end
  end
end

local alive = store.load("alive.dat")
if alive then
  diag.log(("booted; was off for %.0f s, last state %s"):format((util.now() - alive.t) / 1000, tostring(alive.st)))
end
sensors.configure()
term.clear()
local ok, err = pcall(parallel.waitForAny,
  guard("control", control, true), guard("radio", radio, true), guard("safety checks", housekeeping, true),
  guard("lookout", lookout, true), guard("planner", planner), guard("worker", worker), guard("trigger", trigger),
  guard("reporter", reporter), guard("gps", gpsLoop), guard("peripherals", watchPeripherals), guard("screen", screen))
driving.slam()
equip.safe(true)
map.flush(500)
term.setTextColor(colors.white)
term.clear()
term.setCursorPos(1, 1)
print("Vehicle OS stopped. Brakes are on.")
if not ok and not tostring(err):find("Terminated", 1, true) then printError(err) end
