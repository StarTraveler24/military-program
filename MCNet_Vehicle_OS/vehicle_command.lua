-- MCNet headquarters: fleet control on an Advanced Computer, with an optional
-- Advanced Monitor. One pairing code per vehicle.
package.path = "/mcnet/modules/?.lua;" .. package.path
local util = require("util")
local store = require("persistence")
local auth = require("authentication")
local comms = require("communications")
local terrainLib = require("terrain_mapping")
local ui = require("interface")

if not term.isColor() then printError("Headquarters needs an Advanced Computer.") return end

local cfg = store.load("hq.dat", {})
cfg.fleet, cfg.routes = cfg.fleet or {}, cfg.routes or {}
local map = terrainLib.new("map")
local fleet, sel = {}, 1
local draft = {}
local input, confirm, toast
local held, pulse, lastDrive = {}, nil, 0
local running = true
local OFFLINE_MS = 6000

local function save() store.save("hq.dat", cfg) end
local function say(msg, color) toast = { msg = msg, color = color or colors.white, t = util.now() } end

local modem = comms.findModem()
local function transmit(ch, r, m) if modem then pcall(peripheral.call, modem, "transmit", ch, r, m) end end

local function connect(entry)
  local v = { entry = entry, link = comms.newLink(entry.code, "H", transmit), queue = {}, queued = {} }
  fleet[#fleet + 1] = v
  if modem then util.call(modem, "open", v.link.channel) end
  return v
end
for _, e in ipairs(cfg.fleet) do connect(e) end

local function cur() return fleet[sel] end
local function online(v) return v and v.link.lastHeard > 0 and v.link.age() < OFFLINE_MS end
local function state(v) return online(v) and v.st and v.st.st or "OFFLINE" end
local function cmd(v, c, a, label)
  if not v then say("No vehicle selected", colors.orange) return end
  if c ~= "estop" and not online(v) then say(v.entry.name .. " is offline", colors.orange) return end
  say(label .. "...", colors.lightGray)
  v.link.request(c, a, function(ok, info)
    say(label .. (ok and ": done" or ": refused") .. (info and " (" .. tostring(info) .. ")" or ""), ok and colors.lime or colors.orange)
  end)
end

local function enqueue(v, t)
  local k = t.x .. "_" .. t.z
  if not v.queued[k] then v.queued[k] = true v.queue[#v.queue + 1] = { t.x, t.z, k } end
end

local function receive(v, msg)
  local kind, b = v.link.receive(msg)
  if not kind then return end
  if type(b) ~= "table" then return end
  if kind == "st" then
    v.st = b
    if type(b.name) == "string" and b.name ~= v.entry.name then v.entry.name = b.name:sub(1, 20) save() end
    if b.kind ~= v.entry.kind then v.entry.kind = b.kind save() end
    local crit
    for _, a in ipairs(b.alarms or {}) do if a.level == "crit" then crit = a.msg end end
    if b.st == "EMERGENCY_STOP" and v.lastSt ~= "EMERGENCY_STOP" then say(b.name .. ": EMERGENCY STOP, " .. tostring(b.why), colors.red)
    elseif crit and crit ~= v.lastCrit then say(b.name .. ": " .. crit, colors.red)
    elseif v.lastSt and b.st == "PAUSED" and v.lastSt ~= "PAUSED" then say(b.name .. " paused: " .. tostring(b.why), colors.orange)
    elseif v.lastSt and b.why == "arrived" and v.lastSt ~= b.st then say(b.name .. " arrived", colors.lime) end
    v.lastSt, v.lastCrit = b.st, crit
  elseif kind == "dx" then v.dx = b
  elseif kind == "tile" then
    for _, t in ipairs(b) do
      if map.merge(t) then for _, o in ipairs(fleet) do if o ~= v and o.entry.kind ~= "scout" then enqueue(o, t) end end end
    end
  elseif kind == "mreq" and tonumber(b.x) and tonumber(b.z) then
    local r, l = util.clamp(tonumber(b.r) or 4, 0, 8), {}
    for dx = -r, r do for dz = -r, r do
      if map.export(b.x + dx, b.z + dz) then l[#l + 1] = { x = b.x + dx, z = b.z + dz, d = dx * dx + dz * dz } end
    end end
    table.sort(l, function(p, q) return p.d < q.d end)
    for _, t in ipairs(l) do enqueue(v, t) end
    v.sync = true
  end
end

---------------------------------------------------------------- input helpers
local function prompt(label, default, fn) input = { label = label, value = default or "", fn = fn } end
local function sure(label, fn) confirm = { label = label, fn = fn } end

local function addVehicle()
  prompt("Pairing code", "", function(text)
    local code, err = auth.cleanCode(text)
    if not code then say(err, colors.orange) return end
    for _, v in ipairs(fleet) do if auth.cleanCode(v.entry.code) == code then say("Already added", colors.orange) return end end
    local e = { code = code, name = "New vehicle" }
    cfg.fleet[#cfg.fleet + 1] = e
    connect(e)
    sel = #fleet
    save()
    say("Added. Waiting for its first message", colors.lime)
  end)
end
local function removeVehicle(v)
  sure("Remove " .. v.entry.name .. "?", function()
    for i, f in ipairs(fleet) do
      if f == v then
        if modem then util.call(modem, "close", v.link.channel) end
        table.remove(fleet, i) table.remove(cfg.fleet, i)
        break
      end
    end
    sel = util.clamp(sel, 1, math.max(1, #fleet))
    save()
    say("Removed")
  end)
end
local function addPoint(text)
  local x, z = text:match("^%s*(%-?%d+)[%s,]+(%-?%d+)%s*$")
  if not x then say("Type X and Z, for example 120 -340", colors.orange) return end
  if #draft >= 64 then say("64 waypoints is the limit", colors.orange) return end
  draft[#draft + 1] = { x = tonumber(x), z = tonumber(z) }
end

---------------------------------------------------------------- pages
local stateColor = { PARKED = colors.lightGray, MANUAL = colors.yellow, PAUSED = colors.orange, EMERGENCY_STOP = colors.red,
  OFFLINE = colors.pink, MAINTENANCE = colors.orange, RECOVERY = colors.orange }
local function sc(s) return stateColor[s] or colors.lime end
local function nice(s) return (s or ""):gsub("_", " ") end
local function num(v, f) return v and (f or "%.0f"):format(v) or "-" end

local pages = {}
local function empty(d, y) d.text(2, y, "No vehicle yet. Open Fleet and choose Add vehicle.", colors.lightGray) end

pages[1] = { "Fleet", function(d, top, bottom)
  local wide = d.w >= 45
  d.text(2, top, wide and "Vehicle              State            Fuel  Alarms" or "Vehicle        State", colors.pink)
  local y = top + 1
  for i, v in ipairs(fleet) do
    if y > bottom - 2 then break end
    local s = state(v)
    local bg = i == sel and colors.gray or colors.black
    d.fill(1, y, d.w, 1, bg)
    d.text(2, y, v.entry.name, colors.white, bg, wide and 20 or 14)
    d.text(wide and 23 or 17, y, nice(s), sc(s), bg, 15)
    if wide and v.st then
      local f = v.st.fuel
      d.text(40, y, v.entry.kind ~= "scout" and f and f.p and f.p .. "%" or "-", f and f.low and colors.orange or colors.lightGray, bg)
      local n = #(v.st.alarms or {})
      d.text(46, y, n, n > 0 and colors.orange or colors.lightGray, bg)
    end
    d.zone(1, y, d.w, 1, function() sel = i end)
    y = y + 1
  end
  if #fleet == 0 then
    d.text(2, y + 1, "Add a vehicle with the pairing code shown on")
    d.text(2, y + 2, "its computer (press C there).")
  end
  local x = d.button(2, bottom, "Add vehicle", addVehicle)
  d.button(x, bottom, "STOP ALL", function()
    for _, v in ipairs(fleet) do if v.entry.kind ~= "scout" then cmd(v, "estop", "all vehicles", "Stop " .. v.entry.name) end end
  end, "stop")
end }

local function mapMarks(v)
  local m = {}
  for i, p in ipairs(draft) do m[#m + 1] = { x = p.x, z = p.z, ch = tostring(i), fg = colors.yellow } end
  if v and v.dx then for _, p in ipairs(v.dx.path or {}) do m[#m + 1] = { x = p.x, z = p.z, ch = ".", fg = colors.lime } end end
  if v and v.st and v.st.home then m[#m + 1] = { x = v.st.home.x, z = v.st.home.z, ch = "H", fg = colors.magenta } end
  if v and v.st and v.st.nav and v.st.nav.x then m[#m + 1] = { x = v.st.nav.x, z = v.st.nav.z, ch = "X", fg = colors.lime } end
  for _, o in ipairs(fleet) do
    local p = o.st and o.st.pose
    if p and p.x then
      m[#m + 1] = { x = p.x, z = p.z, ch = ui.arrow(p.h) .. (o ~= v and o.entry.name:sub(1, 6) or ""), fg = online(o) and (o == v and colors.white or colors.lightBlue) or colors.red }
    end
  end
  return m
end

pages[2] = { "Map", function(d, top, bottom)
  local v = cur()
  local p = v and v.st and v.st.pose
  d.view = d.view or { x = 0, z = 0, scale = 1, follow = true }
  local m = d.view
  if m.follow and p and p.x then m.x, m.z = p.x, p.z end
  local h = bottom - top - 1
  local class, height = map.get(m.x, m.z)
  local base = p and p.y and util.round(p.y - 3) or (class == terrainLib.GROUND and height or 63)
  d.map(1, top, d.w, h, map, m.x, m.z, m.scale, base, mapMarks(v))
  d.mapKey(bottom - 1, base)
  d.zone(1, top, d.w, h, function(cx, cy)
    local x, z = d.unproject(cx, cy, d.w, h, m.x, m.z, m.scale)
    addPoint(x .. " " .. z)
    say(("Waypoint %.0f at %.0f, %.0f"):format(#draft, x, z), colors.yellow)
  end)
  local function pan(dx, dz) return function() m.follow = false m.x, m.z = m.x + dx * m.scale * 10, m.z + dz * m.scale * 8 end end
  local x = d.button(1, bottom, "-", function() m.scale = math.min(16, m.scale * 2) end)
  x = d.button(x, bottom, "+", function() m.scale = math.max(0.5, m.scale / 2) end)
  x = d.button(x, bottom, "<", pan(-1, 0)) x = d.button(x, bottom, ">", pan(1, 0))
  x = d.button(x, bottom, "^", pan(0, -1)) x = d.button(x, bottom, "v", pan(0, 1))
  x = d.button(x, bottom, "Follow", function() m.follow = not m.follow end, m.follow and "on" or nil)
  x = d.button(x, bottom, "Undo", function() draft[#draft] = nil end, #draft == 0 and "off" or nil)
  d.button(x, bottom, "Go", function() cmd(v, "go", { points = draft }, "Drive to waypoints") end, #draft == 0 and "off" or "on")
end }

local function input3()
  if pulse and util.now() < pulse.till then return pulse.t, pulse.s, pulse.p end
  local function k(a, b, c, e) return ((held[a] or held[c]) and 1 or 0) - ((held[b] or held[e]) and 1 or 0) end
  return k(keys.w, keys.s, keys.up, keys.down), k(keys.d, keys.a, keys.right, keys.left), (held[keys.e] and 1 or 0) - (held[keys.q] and 1 or 0)
end

pages[3] = { "Drive", function(d, top, bottom)
  local v = cur()
  if not v then return empty(d, top + 1) end
  local s = state(v)
  local man = s == "MANUAL"
  local x = d.button(2, top, man and "You have control" or "Take control", function() cmd(v, "manual", nil, "Manual control") end, man and "on" or nil)
  d.button(x, top, "Park", function() cmd(v, "park", nil, "Park") end)
  local p = v.st and v.st.pose or {}
  d.text(2, top + 2, "Speed    " .. num(p.v, "%.1f") .. " blocks/s")
  d.text(2, top + 3, "Heading  " .. num(p.h))
  d.text(2, top + 4, "Tilt     " .. num(p.p) .. " / " .. num(p.r))
  local t, st, pv = input3()
  if not man then t, st, pv = 0, 0, 0 end
  d.text(2, top + 6, "Throttle") d.bar(12, top + 6, 11, math.abs(t), t < 0 and colors.orange or colors.lime)
  d.text(2, top + 7, "Steer    " .. (st > 0 and "right" or (st < 0 and "left" or "straight")) .. (pv ~= 0 and " (pivot)" or ""))
  local function hold(a, b, c) return function() pulse = { t = a, s = b, p = c, till = util.now() + 600 } end end
  local on = not man and "off" or nil
  local px = d.w >= 45 and 30 or 2
  local py = d.w >= 45 and top + 2 or top + 9
  d.button(px + 6, py, "Fwd", hold(1, 0, 0), on, 6)
  d.button(px, py + 2, "Left", hold(0.7, -1, 0), on, 6) d.button(px + 12, py + 2, "Right", hold(0.7, 1, 0), on, 7)
  d.button(px + 6, py + 4, "Back", hold(-1, 0, 0), on, 6)
  if v.st and v.st.spin then
    d.button(px, py + 4, "Piv L", hold(0, 0, -1), on, 6) d.button(px + 12, py + 4, "Piv R", hold(0, 0, 1), on, 7)
  end
  d.text(2, bottom - 1, "Keys: W S drive, A D steer, Q E pivot", colors.lightGray)
  d.text(2, bottom, "B brake   SPACE emergency stop", colors.orange)
end }

pages[4] = { "Missions", function(d, top, bottom)
  local v = cur()
  local mid = math.floor(d.w / 2)
  d.text(2, top, "Waypoints (" .. #draft .. ")", colors.white)
  local rows = bottom - top - 4
  local first = math.max(1, #draft - rows + 1)
  for i = first, #draft do
    d.text(2, top + 1 + i - first, ("%2.0f  %.0f, %.0f"):format(i, draft[i].x, draft[i].z), colors.lightGray, nil, mid - 3)
  end
  d.text(mid, top, "Saved routes", colors.white)
  local names = {}
  for n in pairs(cfg.routes) do names[#names + 1] = n end
  table.sort(names)
  for i, n in ipairs(names) do
    if i > rows then break end
    d.text(mid, top + i, n .. " (" .. #cfg.routes[n] .. ")", colors.lime, nil, d.w - mid - 4)
    d.zone(mid, top + i, d.w - mid - 4, 1, function() draft = util.copy(cfg.routes[n]) say("Loaded " .. n) end)
    d.button(d.w - 3, top + i, "x", function() sure("Delete route " .. n .. "?", function() cfg.routes[n] = nil save() end) end)
  end
  local y = bottom - 2
  local x = d.button(2, y, "Add X Z", function() prompt("X Z", "", addPoint) end)
  x = d.button(x, y, "Add here", function()
    local p = v and v.st and v.st.pose
    if p and p.x then addPoint(util.round(p.x) .. " " .. util.round(p.z)) else say("Position unknown", colors.orange) end
  end)
  x = d.button(x, y, "Undo", function() draft[#draft] = nil end)
  x = d.button(x, y, "Clear", function() draft = {} end)
  d.button(x, y, "Save", function()
    if #draft == 0 then return say("No waypoints to save", colors.orange) end
    prompt("Route name", "", function(n)
      n = n:sub(1, 16)
      if n == "" then return end
      cfg.routes[n] = util.copy(draft)
      save()
      say("Saved " .. n, colors.lime)
    end)
  end)
  local none = #draft == 0 and "off" or "on"
  x = d.button(2, bottom - 1, "Go", function() cmd(v, "go", { points = draft }, "Drive to waypoints") end, none)
  x = d.button(x, bottom - 1, "Patrol", function() cmd(v, "patrol", { points = draft }, "Patrol") end, none)
  x = d.button(x, bottom - 1, "Return home", function() cmd(v, "home", nil, "Return home") end)
  d.button(x, bottom - 1, "Set home", function() cmd(v, "sethome", nil, "Home here") end)
  x = d.button(2, bottom, "Pause", function() cmd(v, "pause", nil, "Pause") end, "warn")
  x = d.button(x, bottom, "Resume", function() cmd(v, "resume", nil, "Resume") end, not (v and v.st and v.st.cp) and "off" or nil)
  local n = v and v.st and v.st.nav
  if n then d.text(x, bottom, ("%.0f/%.0f %s %s"):format(n.i or 0, n.n or 0, n.note ~= "" and n.note or n.ph or "", n.left and n.left .. " left" or ""), colors.lime) end
end }

local aimStep = 5
pages[5] = { "Equip", function(d, top, bottom)
  local v = cur()
  local e = v and v.st and v.st.eq
  if not e then return empty(d, top + 1) end
  local armed = e.armed
  if not e.fitted then d.text(2, top, "No cannon controls connected.", colors.lightGray)
  else
    local x = d.button(2, top, armed and "ARMED - make safe" or "SAFE - arm", function()
      if armed then cmd(v, "arm", false, "Make safe") else sure("Arm the equipment?", function() cmd(v, "arm", true, "Arm") end) end
    end, armed and "stop" or nil)
    if e.fault then d.text(x, top, e.fault, colors.orange) end
    local i = e.i or {}
    d.text(2, top + 2, ("Yaw    %s   target %s"):format(num(i.y, "%.1f"), num(i.ty, "%.1f")))
    d.text(2, top + 3, ("Pitch  %s   target %s"):format(num(i.p, "%.1f"), num(i.tp, "%.1f")))
    d.text(2, top + 4, ("Shafts %s / %s rpm   %s"):format(num(i.ys), num(i.ps), i.a and "assembled" or "not assembled"))
    local off = not armed and "off" or nil
    x = d.button(2, top + 1, e.tracking and "Stop aim" or "Auto aim", function()
      cmd(v, "track", not e.tracking, "Auto aim")
    end, off)
    d.text(x, top + 1, e.target or e.trackError or (e.tracking and "Searching..." or ""),
      e.target and colors.lime or colors.orange)
    local function aim(dy, dp) return function()
      cmd(v, "aim", { y = (i.ty or i.y or 0) + dy, p = (i.tp or i.p or 0) + dp }, "Aim") end end
    x = d.button(2, top + 6, "Yaw -", aim(-aimStep, 0), off) x = d.button(x, top + 6, "Yaw +", aim(aimStep, 0), off)
    x = d.button(x, top + 6, "Pitch -", aim(0, -aimStep), off) x = d.button(x, top + 6, "Pitch +", aim(0, aimStep), off)
    d.button(x, top + 6, "Step " .. aimStep, function() aimStep = aimStep == 5 and 1 or (aimStep == 1 and 15 or 5) end)
    x = d.button(2, top + 8, "FIRE", function() cmd(v, "fire", e.target, "Fire") end, armed and (not e.tracking or e.target) and "stop" or "off")
    x = d.button(x, top + 8, i.a and "Disassemble" or "Assemble", function() cmd(v, "assemble", not i.a, "Assembly") end, off)
    d.button(x, top + 8, "Set angles", function()
      prompt("Yaw Pitch", "", function(t)
        local a, b = t:match("^%s*(%-?[%d.]+)[%s,]+(%-?[%d.]+)%s*$")
        if tonumber(a) and tonumber(b) then cmd(v, "aim", { y = tonumber(a), p = tonumber(b) }, "Aim") else say("Type two numbers", colors.orange) end
      end)
    end, off)
  end
  d.text(2, top + 10, "Ammo: " .. (e.n or 0) .. "  Boxes: " .. (e.boxes or 0), colors.white)
  local y = top + 11
  for name, n in pairs(e.ammo or {}) do
    if y >= bottom then break end
    d.text(2, y, n .. "  " .. name:gsub("^.-:", ""):gsub("_", " "))
    y = y + 1
  end
  if e.feeder or e.direct then
    d.text(30, top + 10, (e.direct and "Direct: " or "Feed hopper: ") .. num(e.feed),
      (e.feed or 0) > 0 and colors.lime or colors.orange)
    local x = d.button(2, bottom, "Reload now", function() cmd(v, "reload", nil, "Reload") end)
    d.text(x, bottom, e.loadStatus or "", colors.lightGray)
  end
end }

local function duration(s) return s and (s > 5400 and ("%.1f h"):format(s / 3600) or ("%.0f min"):format(s / 60)) or "learning..." end
pages[6] = { "Fuel", function(d, top, bottom)
  local v = cur()
  local f = v and v.st and v.st.fuel
  if not f then return empty(d, top + 1) end
  d.bar(2, top, d.w - 10, (f.p or 0) / 100, f.low and colors.orange or colors.lime)
  d.text(d.w - 6, top, (f.p or 0) .. "%", colors.white)
  local rows = {
    { "Status", f.s }, { "Fuel", f.f and f.f:gsub("^.-:", ""):gsub("_", " ") or "none" },
    { "Engine tank", num(f.e) .. " / 4000 mB" }, { "Main tanks", num(f.m) .. " mB" },
    { "Most seen", num(f.c) .. " mB" }, { "Use", f.r and ("%.2f mB/s"):format(f.r) or "learning..." },
    { "Runtime", duration(f.rt) }, { "Range", f.rg and ("%.0f blocks"):format(f.rg) or "learning..." },
  }
  for i, r in ipairs(rows) do d.text(2, top + 1 + i, r[1]) d.text(16, top + 1 + i, r[2] or "-", colors.white) end
  d.button(2, bottom, "Top up engine now", function() cmd(v, "refuel", nil, "Refuel") end)
end }

pages[7] = { "Diag", function(d, top, bottom)
  local v = cur()
  if not v then return empty(d, top + 1) end
  local y = top
  local function row(s, c) if y <= bottom then d.text(2, y, s, c) y = y + 1 end end
  local al = v.st and v.st.alarms or {}
  if #al == 0 then row("No alarms", colors.lime) end
  for i, a in ipairs(al) do if i <= 4 then row(a.msg, a.level == "crit" and colors.red or colors.orange) end end
  local p = v.st and v.st.pose
  if p then row(p.ok and ("Position %.0f %.0f %.0f (%s)"):format(p.x, p.y, p.z, p.src) or "Position: " .. tostring(p.why)) end
  row(("Link: last heard %s, %.0f rejected"):format(v.link.lastHeard > 0 and ("%.1f s ago"):format(v.link.age() / 1000) or "never", v.link.rejected))
  local dx = v.dx or {}
  for _, w in ipairs(dx.wheels or {}) do
    row(("%-13s %4s rpm  brake %s  %s"):format(w.label, num(w.rpm), num(w.brake, "%.1f"), w.fault or "ok"), w.fault and colors.orange or nil)
  end
  for _, s in ipairs(dx.sensors or {}) do row(("%-6s sensor  %s %s"):format(s.d, s.ok and num(s.dist, "%.1f") or "lost", s.hit and s.b or "")) end
  local lg = dx.log or {}
  for i = math.max(1, #lg - math.max(0, bottom - y)), #lg do row(lg[i], colors.pink) end
end }

local settings = {
  { "nav.cruise", "Cruise speed", 0.5 }, { "nav.clearance", "Clearance", 0.5 }, { "nav.standoff", "Stop distance", 0.5 },
  { "nav.maxStep", "Step height", 1 }, { "nav.playerGap", "Player gap", 1 }, { "nav.allowUnknown", "Unsurveyed ground" }, { "nav.pivot", "Turn on the spot" },
  { "fuel.reserve", "Fuel reserve %", 5 }, { "fuel.autoReturn", "Return on low fuel" }, { "manualLimit", "Manual power", 0.1 }, { "autoReload", "Automatic reload" },
}
pages[8] = { "Setup", function(d, top, bottom)
  local v = cur()
  if not v then return empty(d, top + 1) end
  local set = v.dx and v.dx.set
  if v.entry.kind == "scout" then d.text(2, top, "Scouts have no settings.")
  elseif not set then d.text(2, top, "Waiting for the vehicle's settings...")
  else
    for i, s in ipairs(settings) do
      local y = top + i - 1
      if y >= bottom - 1 then break end
      local val = set[s[1]]
      d.text(2, y, s[2])
      local function change(nv) return function()
        set[s[1]] = nv
        cmd(v, "set", { k = s[1], v = nv }, s[2])
      end end
      if s[3] then
        d.button(22, y, "-", change(util.round((val - s[3]) * 100) / 100))
        d.text(26, y, ("%5.4g"):format(val), colors.white)
        d.button(32, y, "+", change(util.round((val + s[3]) * 100) / 100))
      else d.button(22, y, val and "On" or "Off", change(not val), val and "on" or nil, 5) end
    end
  end
  local x = d.button(2, bottom, "Rename", function() prompt("New name", v.entry.name, function(n) if n ~= "" then cmd(v, "name", n:sub(1, 20), "Rename") end end) end)
  local m = state(v) == "MAINTENANCE"
  x = d.button(x, bottom, "Maintenance", function() cmd(v, "maint", not m, "Maintenance") end, m and "warn" or nil)
  x = d.button(x, bottom, "Remove", function() removeVehicle(v) end)
  d.button(x, bottom, "Exit", function() sure("Close headquarters?", function() running = false end) end)
end }

---------------------------------------------------------------- frame
local displays = {}
local function findDisplays()
  local keep = {}
  for _, d in ipairs(displays) do keep[d.name] = d end
  displays = { keep.term or ui.new(term.current(), "term") }
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.hasType(n, "monitor") and util.call(n, "isColor") then
      if not keep[n] then
        util.call(n, "setTextScale", 0.5)
        local w = util.call(n, "getSize")
        if w and w > 110 then util.call(n, "setTextScale", 1) end
        keep[n] = ui.new(peripheral.wrap(n), n)
        keep[n].page = #displays == 1 and 2 or 1
      end
      displays[#displays + 1] = keep[n]
    end
  end
end

local function draw(d)
  d.begin()
  local w, h = d.w, d.h
  d.fill(1, 1, w, 1, colors.gray)
  local total = 0
  for _, p in ipairs(pages) do total = total + #p[1] + 1 end
  if total <= w then
    local x, pad = 1, total + #pages <= w and 2 or 1
    for i, p in ipairs(pages) do
      local bw = #p[1] + pad
      local on = d.page == i
      d.text(x, 1, (pad == 2 and " " or "") .. p[1] .. " ", on and colors.black or colors.lightGray, on and colors.lime or colors.gray, bw)
      d.zone(x, 1, bw, 1, function() d.page = i held = {} end)
      x = x + bw
    end
  else
    local x = d.button(1, 1, "<", function() d.page = (d.page - 2) % #pages + 1 held = {} end)
    d.text(x + 1, 1, pages[d.page][1], colors.lime, colors.gray)
    d.button(w - 2, 1, ">", function() d.page = d.page % #pages + 1 held = {} end)
  end
  local v = cur()
  if v then
    local s = state(v)
    local x = 2
    if #fleet > 1 then x = d.button(1, 2, ">", function() sel = sel % #fleet + 1 end) end
    d.text(x, 2, v.entry.name, colors.white, nil, 14)
    d.text(x + math.min(14, #v.entry.name) + 1, 2, nice(s), sc(s))
    if v.entry.kind ~= "scout" then
      if w >= 45 and (s == "MANUAL" or s == "NAVIGATE" or s == "PATROL" or s == "RECOVERY" or s == "RETURN_TO_BASE") then
        d.button(w - 17, 2, "Brake", function() cmd(v, "pause", nil, "Brake") end, "warn")
      end
      if s == "EMERGENCY_STOP" then
        d.button(w - 9, 2, "Clear", function() sure("Clear the emergency stop?", function() cmd(v, "clear", nil, "Clear stop") end) end, "warn", 9)
      else d.button(w - 9, 2, "E-STOP", function() cmd(v, "estop", nil, "Emergency stop") end, "stop", 9) end
    end
  end
  local ok, err = pcall(pages[d.page][2], d, 4, h - 2)
  if not ok then
    if tostring(err):find("Terminated", 1, true) then error(err, 0) end
    d.text(2, 5, "Page error: " .. tostring(err), colors.red)
  end
  if confirm then
    d.fill(1, h, w, 1, colors.gray)
    d.text(2, h, confirm.label, colors.white, colors.gray, w - 12)
    d.button(w - 9, h, "Yes", function() local c = confirm confirm = nil c.fn() end, "warn")
    d.button(w - 3, h, "No", function() confirm = nil end)
  elseif input then
    d.fill(1, h, w, 1, colors.gray)
    local room = w - #input.label - 5
    d.text(2, h, input.label .. ": " .. (#input.value > room and input.value:sub(-room) or input.value) .. "_", colors.yellow, colors.gray)
  elseif not modem then d.text(2, h, "No wireless or ender modem attached", colors.red)
  elseif toast and util.now() - toast.t < 8000 then d.text(2, h, toast.msg, toast.color) end
  d.finish()
end
local function drawAll() for _, d in ipairs(displays) do draw(d) end end

local function driveTick(force)
  local v = cur()
  if not v or state(v) ~= "MANUAL" then return end
  local t, s, p = input3()
  local active = t ~= 0 or s ~= 0 or p ~= 0
  if active or lastDrive > 0 or force then
    v.link.send("drv", { t = t, s = s, p = p })
    lastDrive = active and 3 or lastDrive - 1        -- a few zeros after release
  end
end

local function main()
  findDisplays()
  drawAll()
  local ticks = 0
  local timer = os.startTimer(0.2)
  local function relevant(k) return k == keys.w or k == keys.a or k == keys.s or k == keys.d or k == keys.q or k == keys.e
    or k == keys.up or k == keys.down or k == keys.left or k == keys.right end
  while running do
    local e, a, b, c, m = os.pullEvent()
    local redraw = true
    if e == "timer" and a == timer then
      timer = os.startTimer(0.2)
      ticks = ticks + 1
      driveTick()
      for _, v in ipairs(fleet) do
        if ticks % 2 == 0 then v.link.tick() end
        if ticks % 5 == 0 then
          local o = {}
          for _, f in ipairs(fleet) do
            local p = f ~= v and online(f) and f.entry.kind ~= "scout" and f.st and f.st.pose
            if p and p.x then o[#o + 1] = { x = p.x, z = p.z } end
          end
          v.link.send("hb", { o = o })
        end
        if ticks % 3 == 0 and online(v) and (#v.queue > 0 or v.sync) then
          local out = {}
          while #out < 3 and #v.queue > 0 do
            local q = table.remove(v.queue, 1)
            v.queued[q[3]] = nil
            out[#out + 1] = map.export(q[1], q[2])
          end
          if #out > 0 then v.link.send("tile", out) end
          if #v.queue == 0 and v.sync then v.sync = false v.link.send("mend", {}) end
        end
      end
      if ticks % 50 == 0 then map.flush(6) end
      redraw = ticks % 3 == 0
    elseif e == "modem_message" and a == modem then
      redraw = false
      for _, v in ipairs(fleet) do if v.link.channel == b then receive(v, m) end end
    elseif e == "mouse_click" then displays[1].click(b, c)
    elseif e == "monitor_touch" then for _, d in ipairs(displays) do if d.name == a then d.click(b, c) end end
    elseif e == "mouse_scroll" and displays[1].page == 2 and displays[1].view then
      local vw = displays[1].view
      vw.scale = util.clamp(a > 0 and vw.scale * 2 or vw.scale / 2, 0.5, 16)
    elseif e == "char" and input then input.value = input.value .. a
    elseif e == "paste" and input then input.value = input.value .. a
    elseif e == "key" then
      if input then
        if a == keys.enter or a == keys.numPadEnter then local i = input input = nil i.fn(i.value)
        elseif a == keys.backspace then input.value = input.value:sub(1, -2)
        elseif a == keys.escape or a == keys.delete then input = nil end
      elseif confirm then
        if a == keys.y or a == keys.enter then local f = confirm confirm = nil f.fn() elseif a == keys.n then confirm = nil end
      elseif displays[1].page == 3 then
        if a == keys.space then cmd(cur(), "estop", nil, "Emergency stop")
        elseif a == keys.b then cmd(cur(), "pause", nil, "Brake")
        elseif relevant(a) then
          redraw = not held[a]
          if not held[a] then held[a] = true driveTick() end
        end
      end
    elseif e == "key_up" then
      if held[a] then held[a] = nil driveTick(true) end
    elseif e == "peripheral" or e == "peripheral_detach" or e == "monitor_resize" or e == "term_resize" then
      if e == "monitor_resize" or e == "term_resize" then
        for _, d in ipairs(displays) do if d.name == (e == "term_resize" and "term" or a) then d.resize() end end
      end
      if e == "peripheral_detach" and a == modem then modem = nil end
      findDisplays()
      if not modem then
        modem = comms.findModem()
        if modem then for _, v in ipairs(fleet) do util.call(modem, "open", v.link.channel) end end
      end
    end
    if redraw then drawAll() end
  end
end

if modem then for _, v in ipairs(fleet) do util.call(modem, "open", v.link.channel) end end
local ok, err = pcall(main)
map.flush(500)
save()
for i = 0, 15 do term.setPaletteColor(2 ^ i, term.nativePaletteColor(2 ^ i)) end
term.setBackgroundColor(colors.black) term.setTextColor(colors.white)
term.clear() term.setCursorPos(1, 1)
if not ok and not tostring(err):find("Terminated", 1, true) then
  store.log("headquarters crashed: " .. tostring(err))
  printError(err)
  print("Restarting in 5 s. Hold Ctrl+T to cancel.")
  sleep(5)
  os.reboot()
end
print("Headquarters closed.")
