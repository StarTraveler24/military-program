-- World position, heading and tilt.
--
-- Heading and tilt: Navigation Table getOrientation() (the assembly's rotation).
-- Position, in order of preference:
--   1. lodestone: the table holds a compass bound to a lodestone at known
--      coordinates; direction + distance + height difference give the position.
--   2. gps: own solver, because the stock gps.locate() ignores modems that are
--      only reachable over the wired network. Public GPS replies are
--      unauthenticated; the private network (private_gps.lua) is signed.
local util = require("util")
local hardware = require("hardware")
local M = {}

-- Rotate v by quaternion q = {x,y,z,w}.
function M.rotate(q, x, y, z)
  local qx, qy, qz, qw = q[1], q[2], q[3], q[4]
  local tx, ty, tz = 2 * (qy * z - qz * y), 2 * (qz * x - qx * z), 2 * (qx * y - qy * x)
  return x + qw * tx + qy * tz - qz * ty, y + qw * ty + qz * tx - qx * tz, z + qw * tz + qx * ty - qy * tx
end

-- Compass bearing of a world direction: 0 north, 90 east.
function M.bearing(dx, dz) return math.deg(math.atan2(dx, -dz)) % 360 end

-- Navigation table reading -> table position. angle is getRelativeAngle():
-- atan2(z, x) of the target direction inside the vehicle's own frame.
function M.lodestoneFix(q, angle, dist, dy, target)
  if not dist or dist <= 0.5 then return nil, "too close to lodestone" end
  local a = math.rad(angle)
  local ca, sa = math.cos(a), math.sin(a)
  local _, ex = M.rotate(q, 1, 0, 0)     -- world-up part of each local axis
  local _, ey = M.rotate(q, 0, 1, 0)
  local _, ez = M.rotate(q, 0, 0, 1)
  local A, B = ex * ca + ez * sa, ey
  local H = math.sqrt(A * A + B * B)
  if H < 1e-6 then return nil, "vehicle on its side" end
  local s = util.clamp(dy / dist / H, -1, 1)
  local phi, d = math.atan2(B, A), math.acos(s)
  local best
  for _, t in ipairs { phi - d, phi + d } do
    t = (t + math.pi) % (2 * math.pi) - math.pi
    if math.abs(t) <= math.pi / 2 + 1e-9 and (not best or math.abs(t) < math.abs(best)) then best = t end
  end
  if not best then return nil, "no solution" end
  local r = math.cos(best)
  local ux, uy, uz = M.rotate(q, r * ca, math.sin(best), r * sa)
  return target.x - ux * dist, target.y - uy * dist, target.z - uz * dist
end

-- Least-squares GPS from {x,y,z,d} fixes. hint picks between mirror solutions.
function M.solveGps(fixes, hint)
  if #fixes < 4 then return nil, "need 4 GPS hosts, heard " .. #fixes end
  local cx, cy, cz = 0, 0, 0
  for _, f in ipairs(fixes) do cx, cy, cz = cx + f[1], cy + f[2], cz + f[3] end
  cx, cy, cz = cx / #fixes, cy / #fixes, cz / #fixes
  local starts = { { cx, cy + 60, cz }, { cx, cy - 60, cz }, { cx + 60, cy, cz }, { cx, cy, cz - 60 } }
  if hint then table.insert(starts, 1, { hint.x, hint.y, hint.z }) end
  local sols = {}
  for _, p in ipairs(starts) do
    local x, y, z = p[1], p[2], p[3]
    local err
    for _ = 1, 25 do
      local m = { 1e-6, 0, 0, 1e-6, 0, 1e-6 }
      local b1, b2, b3 = 0, 0, 0
      err = 0
      for _, f in ipairs(fixes) do
        local dx, dy, dz = x - f[1], y - f[2], z - f[3]
        local r = math.max(1e-6, math.sqrt(dx * dx + dy * dy + dz * dz))
        local e = r - f[4]
        dx, dy, dz = dx / r, dy / r, dz / r
        m[1], m[2], m[3] = m[1] + dx * dx, m[2] + dx * dy, m[3] + dx * dz
        m[4], m[5], m[6] = m[4] + dy * dy, m[5] + dy * dz, m[6] + dz * dz
        b1, b2, b3 = b1 - dx * e, b2 - dy * e, b3 - dz * e
        err = math.max(err, math.abs(e))
      end
      local a, b, c, d, e, f = m[1], m[2], m[3], m[4], m[5], m[6]
      local det = a * (d * f - e * e) - b * (b * f - c * e) + c * (b * e - c * d)
      if math.abs(det) < 1e-15 then break end
      local sx = (b1 * (d * f - e * e) - b * (b2 * f - e * b3) + c * (b2 * e - d * b3)) / det
      local sy = (a * (b2 * f - e * b3) - b1 * (b * f - c * e) + c * (b * b3 - b2 * c)) / det
      local sz = (a * (d * b3 - b2 * e) - b * (b * b3 - b2 * c) + b1 * (b * e - c * d)) / det
      local n = math.sqrt(sx * sx + sy * sy + sz * sz)
      if n > 200 then sx, sy, sz = sx * 200 / n, sy * 200 / n, sz * 200 / n end
      x, y, z = x + sx, y + sy, z + sz
      if n < 1e-4 then break end
    end
    if err and err < 1.5 then
      local dup = false
      for _, s in ipairs(sols) do
        if math.abs(s[1] - x) + math.abs(s[2] - y) + math.abs(s[3] - z) < 2 then dup = true end
      end
      if not dup then sols[#sols + 1] = { x, y, z } end
    end
  end
  if #sols == 0 then return nil, "GPS hosts disagree" end
  if #sols > 1 then
    if not hint then return nil, "GPS ambiguous: hosts are in one plane" end
    table.sort(sols, function(a, b)
      return (a[1] - hint.x) ^ 2 + (a[2] - hint.y) ^ 2 + (a[3] - hint.z) ^ 2
        < (b[1] - hint.x) ^ 2 + (b[2] - hint.y) ^ 2 + (b[3] - hint.z) ^ 2
    end)
  end
  return sols[1][1], sols[1][2], sols[1][3]
end

function M.new(cfg)
  local self = { ok = false, reason = "starting", source = "none", speed = nil }
  local hist = {}
  local gps, lode = nil, { d = nil, t = 0 }
  local last

  -- From the measuring block back to the vehicle reference point.
  local function shift(x, y, z, o)
    return x - self.fwd[1] * o.f - self.up[1] * o.u - self.right[1] * o.r,
      y - self.fwd[2] * o.f - self.up[2] * o.u - self.right[2] * o.r,
      z - self.fwd[3] * o.f - self.up[3] * o.u - self.right[3] * o.r
  end

  -- t: when it was measured. Two recent fixes give a velocity, which carries the
  -- position forward until the next one.
  function self.setGps(x, y, z, t)
    t = t or util.now()
    local new = { x = x, y = y, z = z, t = t, vx = 0, vy = 0, vz = 0 }
    local dt = gps and (t - gps.t) / 1000
    if dt and dt > 0.2 and dt < 1.5 then
      local vx, vy, vz = (x - gps.x) / dt, (y - gps.y) / dt, (z - gps.z) / dt
      local v = math.sqrt(vx * vx + vy * vy + vz * vz)
      if v > 0.5 and v < 40 then new.vx, new.vy, new.vz = vx, vy, vz end
    end
    gps = new
  end
  local function gpsPoint(now)
    local age = util.clamp((now - gps.t) / 1000, 0, 0.6)
    return shift(gps.x + gps.vx * age, gps.y + gps.vy * age, gps.z + gps.vz * age, cfg.modemOffset)
  end

  local function axes(q)
    local a = hardware.axes[cfg.forward]
    local f = { M.rotate(q, a.x, 0, a.z) }
    local r = { M.rotate(q, -a.z, 0, a.x) }
    local u = { M.rotate(q, 0, 1, 0) }
    return f, r, u
  end

  -- Vehicle-frame offset (forward, up, right) -> world point.
  function self.point(f, u, r)
    if not self.ok then return nil end
    return self.x + self.fwd[1] * f + self.up[1] * u + self.right[1] * r,
      self.y + self.fwd[2] * f + self.up[2] * u + self.right[2] * r,
      self.z + self.fwd[3] * f + self.up[3] * u + self.right[3] * r
  end

  local function fail(why)
    self.ok, self.reason = false, why
    self.speed = nil
    hist = {}
    return false
  end

  function self.update()
    local now = util.now()
    local nav = cfg.hw.nav
    if not nav then self.attitude = false return fail("no Navigation Table connected") end
    local q, err = util.call(nav, "getOrientation")
    if type(q) ~= "table" or not q[4] then self.attitude = false return fail("Navigation Table: " .. tostring(err)) end
    local n = math.sqrt(q[1] ^ 2 + q[2] ^ 2 + q[3] ^ 2 + q[4] ^ 2)
    if n < 0.5 then self.attitude = false return fail("bad orientation") end
    for i = 1, 4 do q[i] = q[i] / n end
    self.q = q
    self.fwd, self.right, self.up = axes(q)
    self.heading = M.bearing(self.fwd[1], self.fwd[3])
    self.pitch = math.deg(math.asin(util.clamp(self.fwd[2], -1, 1)))
    self.roll = math.deg(math.asin(util.clamp(-self.right[2], -1, 1)))
    self.attitude = true

    local x, y, z, src, why
    local ls = cfg.lodestone
    if cfg.positionSource ~= "gps" then
      if not ls then why = "lodestone coordinates not set"
      elseif not util.call(nav, "hasTarget") then why = "no compass in the Navigation Table"
      else
        local meta = util.call(nav, "getTargetMetadata")
        if type(meta) == "table" and meta.kind == "spawn" then
          why = "compass is not bound to a lodestone"
        else
          local d = util.call(nav, "getDistanceToTarget")
          local dy = util.call(nav, "getVerticalOffsetToTarget")
          local ang = util.call(nav, "getRelativeAngle")
          local rate = util.call(nav, "getClosureRate") or 0
          if d and dy and ang then
            -- The table refreshes distance about twice a second; carry it forward.
            if d ~= lode.d then lode.d, lode.t = d, now end
            local age = math.min(0.6, (now - lode.t) / 1000)
            if math.abs(rate) > 60 then rate = 0 end
            local de = d - rate * age
            x, y, z = M.lodestoneFix(q, ang, de, dy, { x = ls.x + 0.5, y = ls.y + 0.5, z = ls.z + 0.5 })
            if x then src = "lodestone" else why = y end
            if x then x, y, z = shift(x, y, z, cfg.navOffset) end
          end
        end
      end
    end
    if not x and cfg.positionSource ~= "lodestone" then
      if gps and now - gps.t < 2500 then
        x, y, z = gpsPoint(now)
        src = "gps"
      else why = (why and why .. "; " or "") .. "no GPS fix" .. (self.gpsWhy and ": " .. self.gpsWhy or "") end
    end
    if not x then return fail(why or "no position") end
    -- Two independent sources: how far apart are they? Only meaningful at rest.
    self.gap = nil
    if src == "lodestone" and gps and now - gps.t < 1500 and math.abs(self.speed or 0) < 0.2 then
      local a, b, c = gpsPoint(now)
      self.gap = math.sqrt((a - x) ^ 2 + (b - y) ^ 2 + (c - z) ^ 2)
    end

    if last and last.src == src and now > last.t then
      local dt = (now - last.t) / 1000
      local jump = math.sqrt((x - last.x) ^ 2 + (y - last.y) ^ 2 + (z - last.z) ^ 2)
      if dt < 3 and jump > 4 + 60 * dt then
        self.jumps = (self.jumps or 0) + 1
        if self.jumps < 5 then return fail("position jumped " .. util.round(jump) .. " blocks") end
        hist = {}
      end
    end
    if not last or last.src ~= src then hist = {} end
    self.jumps = 0
    last = { x = x, y = y, z = z, t = now, src = src }

    hist[#hist + 1] = { x = x, z = z, t = now }
    while #hist > 2 and now - hist[1].t > 900 do table.remove(hist, 1) end
    local h = hist[1]
    if now - h.t >= 300 then
      local dt = (now - h.t) / 1000
      local vx, vz = (x - h.x) / dt, (z - h.z) / dt
      self.speed = vx * self.fwd[1] + vz * self.fwd[3]
      self.ground = math.sqrt(vx * vx + vz * vz)
    end
    self.x, self.y, self.z, self.source = x, y, z, src
    self.ok, self.reason = true, "ok"
    return true
  end

  return self
end

return M
