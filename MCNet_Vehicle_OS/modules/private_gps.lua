-- Private GPS: signed and encrypted position beacons from your own hosts.
--
-- Hosts broadcast together twice a second and vehicles only listen, so a vehicle
-- never gives itself away by asking. Distance comes from the modem, position
-- from the signed message. The GPS code is separate from any pairing code.
local util = require("util")
local auth = require("authentication")
local M = {}

M.SLOT = 500         -- all hosts transmit at the same multiple of this, in ms
M.FRESH_MS = 2000    -- computers share the server clock
M.COLLECT_MS = 120   -- wait this long for the rest of a round

-- The host id is the message number: it keeps the nonce unique between hosts
-- that transmit in the same millisecond.
function M.beacon(keys, id, x, y, z)
  return auth.seal(keys, "G", util.now(), id, textutils.serialise({ x = x, y = y, z = z }, { compact = true }))
end

local function miss(fixes, x, y, z)
  local worst = 0
  for _, f in ipairs(fixes) do
    worst = math.max(worst, math.abs(math.sqrt((x - f[1]) ^ 2 + (y - f[2]) ^ 2 + (z - f[3]) ^ 2) - f[4]))
  end
  return worst
end

-- Position from one round. With 5 or more hosts, one wrong host is left out.
-- Returns x, y, z, id of the host left out; or nil, reason.
function M.solve(solver, fixes, hint)
  local x, y, z = solver(fixes, hint)
  local err = x and miss(fixes, x, y, z) or math.huge
  if err <= 0.6 or #fixes < 5 then return x, y, z end
  local best, bad
  for skip = 1, #fixes do
    local rest = {}
    for i, f in ipairs(fixes) do if i ~= skip then rest[#rest + 1] = f end end
    local a, b, c = solver(rest, hint)
    if a then
      local e = miss(rest, a, b, c)
      if not best or e < best[4] then best, bad = { a, b, c, e }, fixes[skip].id end
    end
  end
  if best and best[4] < 0.6 then return best[1], best[2], best[3], bad end
  return x, y, z
end

function M.newReceiver(code, solver)
  local self = { keys = auth.keys(code), hosts = {}, rejected = 0, heard = 0, why = "no hosts heard" }
  self.channel = self.keys.channel
  local rounds = {}

  function self.receive(msg, dist)
    if type(msg) ~= "table" or msg.d ~= "G" or type(msg.t) ~= "number" or type(msg.n) ~= "number" then return end
    if type(dist) ~= "number" then return end              -- another dimension
    local now, old = util.now(), self.hosts[msg.n]
    -- A recorded beacon arrives after the original, so it is never newer.
    if math.abs(now - msg.t) > M.FRESH_MS or (old and msg.t <= old.t) then self.rejected = self.rejected + 1 return end
    local plain = auth.open(self.keys, "G", msg)
    local p = plain and textutils.unserialise(plain)
    if type(p) ~= "table" or type(p.x) ~= "number" or type(p.y) ~= "number" or type(p.z) ~= "number" then
      self.rejected = self.rejected + 1
      return
    end
    local h = { id = msg.n, t = msg.t, x = p.x, y = p.y, z = p.z, dist = dist }
    self.hosts[msg.n] = h
    local slot = math.floor(msg.t / M.SLOT + 0.5)
    local r = rounds[slot]
    if not r then r = { at = now, t = msg.t, fixes = {} } rounds[slot] = r end
    r.fixes[#r.fixes + 1] = { h.x, h.y, h.z, dist, id = h.id }
    return h
  end

  -- Newest finished round as x, y, z, time. Call about ten times a second.
  function self.poll(hint)
    local now, pick = util.now(), nil
    for slot, r in pairs(rounds) do if now - r.at >= M.COLLECT_MS and (not pick or slot > pick) then pick = slot end end
    if not pick then
      if self.last and now - self.last > 3000 then self.heard, self.why = 0, "no hosts heard" end
      return nil
    end
    local r = rounds[pick]
    for slot in pairs(rounds) do if slot <= pick then rounds[slot] = nil end end
    self.heard, self.last = #r.fixes, now
    local x, y, z, bad = M.solve(solver, r.fixes, hint)
    if not x then self.why = y return nil end
    self.why, self.suspect = nil, bad
    return x, y, z, r.t
  end

  return self
end

-- Receive until stopped. onFix(x, y, z, t) runs for every position; hint is an
-- optional table with the last known x, y, z.
function M.listen(rx, modem, onFix, hint)
  util.call(modem, "open", rx.channel)
  parallel.waitForAny(function()
    while true do
      local _, side, ch, _, msg, dist = os.pullEvent("modem_message")
      if side == modem and ch == rx.channel then rx.receive(msg, dist) end
    end
  end, function()
    while true do
      local x, y, z, t = rx.poll(hint and hint.x and hint or nil)
      if x then onFix(x, y, z, t) end
      sleep(0.1)
    end
  end)
end

-- One position, or nil, reason.
function M.once(rx, modem, seconds)
  local fix
  parallel.waitForAny(function() sleep(seconds or 3) end, function()
    M.listen(rx, modem, function(...) fix = { ... } os.queueEvent("mcnet_fix") end)
  end, function() os.pullEvent("mcnet_fix") end)
  if fix then return table.unpack(fix, 1, 4) end
  return nil, rx.why or "no position"
end

-- True when the points lie in (nearly) one plane, which leaves two possible positions.
function M.flat(points)
  local a = points[1]
  for i = 2, #points do for j = i + 1, #points do for k = j + 1, #points do
    local b, c, d = points[i], points[j], points[k]
    local ux, uy, uz = b.x - a.x, b.y - a.y, b.z - a.z
    local vx, vy, vz = c.x - a.x, c.y - a.y, c.z - a.z
    local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
    local n = math.sqrt(nx * nx + ny * ny + nz * nz)
    if n > 1 and math.abs(nx * (d.x - a.x) + ny * (d.y - a.y) + nz * (d.z - a.z)) / n >= 4 then return false end
  end end end
  return true
end

return M
