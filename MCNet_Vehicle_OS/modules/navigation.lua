-- Route planning (A* over the terrain map), path following, missions, recovery.
local util = require("util")
local terrain = require("terrain_mapping")
local M = {}

local CELL = 2

-- Binary heap keyed by f.
local function heap()
  local h, n = {}, 0
  return {
    push = function(f, v)
      n = n + 1
      local i = n
      while i > 1 do
        local p = math.floor(i / 2)
        if h[p][1] <= f then break end
        h[i] = h[p] i = p
      end
      h[i] = { f, v }
    end,
    pop = function()
      if n == 0 then return nil end
      local top, last = h[1], h[n]
      h[n] = nil n = n - 1
      if n > 0 then
        local i = 1
        while true do
          local c = i * 2
          if c > n then break end
          if c < n and h[c + 1][1] < h[c][1] then c = c + 1 end
          if h[c][1] >= last[1] then break end
          h[i] = h[c] i = c
        end
        h[i] = last
      end
      return top[2], top[1]
    end,
  }
end

-- opts: radius (clearance in blocks), maxStep, allowUnknown, horizon, maxNodes, pause()
-- Returns list of {x,z}, complete(boolean) or nil, reason.
function M.plan(map, sx, sz, gx, gz, opts)
  local radius, horizon = opts.radius, opts.horizon or 72
  local disc = {}
  for dx = -math.ceil(radius), math.ceil(radius) do
    for dz = -math.ceil(radius), math.ceil(radius) do
      if dx * dx + dz * dz <= radius * radius then disc[#disc + 1] = { dx, dz } end
    end
  end
  -- Column state: false = impassable, else true (known) or nil (unknown)
  local colCache = {}
  local function column(x, z)
    local k = x * 65536 + z
    local v = colCache[k]
    if v ~= nil then return v end
    local class, y = map.get(x, z)
    if class == terrain.UNKNOWN then v = 0
    elseif class ~= terrain.GROUND then v = -1
    else
      v = 1
      for i = 1, 2 do
        local c2, y2 = map.get(x + (i == 1 and 1 or 0), z + (i == 2 and 1 or 0))
        if c2 == terrain.GROUND and math.abs(y2 - y) > opts.maxStep then v = -1 end
      end
    end
    colCache[k] = v
    return v
  end
  local cellCache = {}
  -- Cost multiplier of standing here, or nil if blocked.
  local function cost(cx, cz)
    local k = cx * 65536 + cz
    local v = cellCache[k]
    if v ~= nil then return v or nil end
    local x, z = cx * CELL, cz * CELL
    local near = (x - sx) ^ 2 + (z - sz) ^ 2 < (radius + 3) ^ 2
    local bad, unknown = false, 0
    for _, d in ipairs(disc) do
      -- Next to the start only the hull core must be clear, or a vehicle that
      -- stopped close to a wall could never plan its way out.
      if not near or d[1] * d[1] + d[2] * d[2] <= 4 then
        local s = column(x + d[1], z + d[2])
        if s < 0 then bad = true break end
        if s == 0 then unknown = unknown + 1 end
      end
    end
    if bad then v = false
    elseif unknown > 0 and not opts.allowUnknown and not near then v = false
    else v = 1 + 1.5 * unknown / #disc end
    cellCache[k] = v
    return v or nil
  end

  local function cellOf(v) return math.floor(v / CELL + 0.5) end
  local s1, s2, g1, g2 = cellOf(sx), cellOf(sz), cellOf(gx), cellOf(gz)
  local function h(a, b)
    local dx, dz = math.abs(a - g1), math.abs(b - g2)
    return math.max(dx, dz) + 0.4142 * math.min(dx, dz)
  end
  local open, came, g, closed = heap(), {}, {}, {}
  local function id(a, b) return a * 65536 + b end
  local start = id(s1, s2)
  g[start] = 0
  open.push(h(s1, s2), { s1, s2 })
  local endK, complete
  local expanded = 0
  local far = (horizon / CELL) ^ 2
  while true do
    local n = open.pop()
    if not n then return nil, "no route: blocked" .. (opts.allowUnknown and "" or " or not surveyed") end
    local k = id(n[1], n[2])
    if not closed[k] then
      closed[k] = n
      if math.abs(n[1] - g1) <= 1 and math.abs(n[2] - g2) <= 1 then endK, complete = k, true break end
      if (n[1] - s1) ^ 2 + (n[2] - s2) ^ 2 >= far then endK, complete = k, false break end
      expanded = expanded + 1
      if expanded > (opts.maxNodes or 6000) then return nil, "route search too large" end
      if expanded % 150 == 0 and opts.pause then opts.pause() end
      for dx = -1, 1 do
        for dz = -1, 1 do
          if dx ~= 0 or dz ~= 0 then
            local a, b = n[1] + dx, n[2] + dz
            local kk = id(a, b)
            if not closed[kk] then
              local c = cost(a, b)
              if c then
                local ng = g[k] + c * ((dx ~= 0 and dz ~= 0) and 1.4142 or 1)
                if not g[kk] or ng < g[kk] then
                  g[kk], came[kk] = ng, k
                  open.push(ng + h(a, b), { a, b })
                end
              end
            end
          end
        end
      end
    end
  end
  local cells = {}
  while endK do
    table.insert(cells, 1, closed[endK])
    endK = came[endK]
  end
  local path = {}
  for i, c in ipairs(cells) do
    local a, b = cells[i - 1], cells[i + 1]
    if not a or not b or c[1] - a[1] ~= b[1] - c[1] or c[2] - a[2] ~= b[2] - c[2] or i % 6 == 0 then
      path[#path + 1] = { x = c[1] * CELL, z = c[2] * CELL }
    end
  end
  if complete then path[#path] = { x = gx, z = gz } end
  return path, complete
end

-- Point on the path a given distance ahead of the closest point.
function M.lookahead(path, x, z, from, ahead)
  local bestI, bestT, bestD = from, 0, math.huge
  for i = from, math.min(#path - 1, from + 6) do
    local a, b = path[i], path[i + 1]
    local dx, dz = b.x - a.x, b.z - a.z
    local len2 = dx * dx + dz * dz
    local t = len2 > 0 and util.clamp(((x - a.x) * dx + (z - a.z) * dz) / len2, 0, 1) or 0
    local d = (a.x + dx * t - x) ^ 2 + (a.z + dz * t - z) ^ 2
    if d < bestD - 1e-9 then bestI, bestT, bestD = i, t, d end
  end
  local i, t, left = bestI, bestT, ahead
  while i < #path do
    local a, b = path[i], path[i + 1]
    local len = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
    if len * (1 - t) >= left and len > 0 then
      local tt = t + left / len
      return { x = a.x + (b.x - a.x) * tt, z = a.z + (b.z - a.z) * tt }, bestI, math.sqrt(bestD)
    end
    left = left - len * (1 - t)
    i, t = i + 1, 0
  end
  return path[#path], bestI, math.sqrt(math.min(bestD, 1e12))
end

-- Is the next part of the path still free, given what the map has learned?
function M.pathClear(map, path, seg, x, z, radius, reach)
  local done, px, pz = 0, x, z
  for i = seg + 1, #path do
    local dx, dz = path[i].x - px, path[i].z - pz
    local len = math.sqrt(dx * dx + dz * dz)
    for s = 0, len, 2 do
      if done + s > reach then return true end
      if done + s > radius then                      -- the hull already covers less than this
        local cx, cz = px + dx * s / math.max(len, 1e-6), pz + dz * s / math.max(len, 1e-6)
        for a = -radius, radius, 1.5 do
          for b = -radius, radius, 1.5 do
            if a * a + b * b <= radius * radius then
              local class = map.get(cx + a, cz + b)
              if class > terrain.GROUND then return false end
            end
          end
        end
      end
    end
    done, px, pz = done + len, path[i].x, path[i].z
  end
  return true
end

-- Navigator: owns the mission and turns pose + map into drive commands.
-- d: { cfg, pose, map, driving, sensors, log(msg), alarm(msg) }
function M.new(d)
  local cfg = d.cfg.nav
  local self = { mission = nil, path = nil, phase = "idle", retries = 0, note = "" }
  local needPlan, stillSince, backing, turning = false, nil, nil, nil
  local planSeq = 0
  -- A stalled drive can indicate a corner contact between optical beams.
  -- Keep guesses local to this trip, never write them to the shared map.
  local contacts = {}
  local function rememberContact()
    local pose = d.pose
    local x, _, z = pose.point(8, 0, 0)
    contacts[#contacts + 1] = { x = x, z = z, expires = util.now() + 60000 }
    if #contacts > 6 then table.remove(contacts, 1) end
  end
  local function planningMap()
    local now = util.now()
    while contacts[1] and contacts[1].expires <= now do table.remove(contacts, 1) end
    if #contacts == 0 then return d.map end
    local active = contacts
    return { get = function(x, z)
      for _, c in ipairs(active) do
        if (x - c.x)^2 + (z - c.z)^2 <= 16 then return terrain.OBSTACLE end
      end
      return d.map.get(x, z)
    end }
  end

  function self.start(mission)
    if mission ~= self.mission then contacts = {} end
    self.mission, self.attempts, self.goal = mission, 0, nil
    mission.i = mission.i or 1
    self.path, self.retries, self.phase, self.note = nil, 0, "planning", "planning route"
    needPlan, stillSince, backing, turning = true, nil, nil, nil
    planSeq = planSeq + 1
  end
  function self.cancel()
    self.mission, self.path, self.phase, needPlan = nil, nil, "idle", false
    planSeq = planSeq + 1
  end
  function self.hold()                       -- keep the mission, drop the route
    self.path, needPlan = nil, false
    planSeq = planSeq + 1
  end
  function self.resume()
    if self.mission then self.start(self.mission) return true end
    return false
  end
  function self.target() return self.mission and self.mission.points[self.mission.i] end

  -- Unsurveyed ground needs a front sensor and two down sensors at the front
  -- corners: a single centre one misses an edge approached at an angle.
  function self.allowUnknown()
    return cfg.allowUnknown and d.sensors.has("front") and d.sensors.count("down") >= 2
  end

  -- Run in its own coroutine: planning may take many ticks.
  function self.planStep(pause)
    if not needPlan or not self.mission or not d.pose.ok then return end
    if d.mapReady and not d.mapReady() then self.note = "receiving map" return end
    needPlan = false
    local seq, t = planSeq, self.target()
    local path, complete = M.plan(planningMap(), d.pose.x, d.pose.z, t.x, t.z, {
      radius = cfg.clearance, maxStep = cfg.maxStep, allowUnknown = self.allowUnknown(),
      horizon = cfg.horizon, maxNodes = cfg.maxNodes, pause = pause,
    })
    if seq ~= planSeq then return end        -- mission changed while planning
    if path then
      self.path, self.complete, self.seg = path, complete, 1
      self.phase, self.note = "driving", ""
    else
      self.phase, self.note = "failed", complete
    end
  end

  local function replan(why)
    d.driving.set(0, 0)
    self.path, self.phase, self.note = nil, "planning", why
    needPlan = true
  end

  -- A sensed obstacle teaches the map something, so it is allowed more attempts
  -- than being stuck for no visible reason.
  local function recover(why)
    self.retries = self.retries + (why == "stuck" and 3 or 1)
    self.attempts = (self.attempts or 0) + 1
    if self.retries > cfg.maxRetries * 3 then
      self.phase, self.note = "failed", why .. " after " .. self.attempts .. " attempts"
      d.driving.set(0, 0)
      return
    end
    -- Cancel any path extension still running in the planner coroutine.
    planSeq, needPlan, turning = planSeq + 1, false, nil
    d.driving.set(0, 0)
    if why == "stuck" then rememberContact() end
    d.log("recovery " .. self.attempts .. ": " .. why)
    self.phase, self.note = "backing", why
    backing = { t = util.now(), x = d.pose.x, z = d.pose.z, steer = (self.attempts % 2 == 0) and 0.7 or -0.7 }
    stillSince = nil
  end

  -- Called about five times a second while a mission is active.
  -- Returns "running", "arrived" (mission finished) or "failed".
  function self.step()
    local m, pose, drv = self.mission, d.pose, d.driving
    if not m then return "failed" end
    if self.phase == "failed" then drv.set(0, 0) return "failed" end
    if not pose.ok then drv.set(0, 0) return "running" end       -- caller times this out
    local now = util.now()
    local speed = pose.speed or 0

    if self.phase == "backing" then
      if d.sensors.waiting() then drv.set(0, 0) return "running" end
      local moved = math.sqrt((pose.x - backing.x) ^ 2 + (pose.z - backing.z) ^ 2)
      if moved > cfg.backup or now - backing.t > 6000 or d.sensors.blockedBehind() then
        replan("replanning after backing up")
      else drv.cruise(-cfg.crawl, pose.speed, backing.steer) end
      return "running"
    end
    if self.phase ~= "driving" or not self.path then drv.set(0, 0) return "running" end

    local t = self.target()
    local dist = math.sqrt((t.x - pose.x) ^ 2 + (t.z - pose.z) ^ 2)
    self.remaining = dist
    -- Searching along an endless wall or cliff must come to an end.
    if self.goal ~= t or dist < self.best - 2 then self.goal, self.best, self.bestAt = t, dist, now
    elseif now - self.bestAt > cfg.noProgressMs then
      drv.set(0, 0)
      self.phase, self.note = "failed", "no way through found"
      return "failed"
    end
    if dist < cfg.arrive then
      self.retries, self.attempts = 0, 0
      if m.i < #m.points then m.i = m.i + 1
      elseif m.loop then m.i = 1
      else
        drv.set(0, 0)
        self.phase, self.path = "idle", nil
        return "arrived"
      end
      self.path, self.phase, needPlan = nil, "planning", true
      planSeq = planSeq + 1
      return "running"
    end

    if math.abs(pose.pitch) > cfg.maxTilt or math.abs(pose.roll) > cfg.maxTilt then
      drv.set(0, 0)
      self.phase, self.note = "failed", "slope too steep"
      return "failed"
    end

    -- Obstacle and drop sensing
    local stop = speed * speed / (2 * cfg.decel) + math.max(0, speed) * 0.5
    local wait = d.sensors.waiting()
    if wait then
      self.bestAt = now
      drv.set(0, 0)
      self.note, stillSince = wait, nil
      return "running"
    end
    self.note = ""
    local gap, why = d.sensors.ahead()
    if why and why:match("^sensor ") then
      drv.set(0, 0)
      self.phase, self.note = "failed", why
      return "failed"
    end
    local ahead = util.clamp(4 + math.abs(speed) * 0.7, 4, 9)
    local aim, seg, off = M.lookahead(self.path, pose.x, pose.z, self.seg, ahead)
    self.seg = seg
    if off > cfg.offRoute then replan("off route") return "running" end
    if now - (self.checked or 0) > 400 then
      self.checked = now
      if not M.pathClear(d.map, self.path, seg, pose.x, pose.z, cfg.clearance - 1.5, 20) then
        replan("rerouting")
        return "running"
      end
    end
    local tail = self.path[#self.path]
    if not self.complete and (tail.x - pose.x) ^ 2 + (tail.z - pose.z) ^ 2 < 24 * 24 then
      if not needPlan then needPlan = true end                -- extend while moving
    end

    local n = math.sqrt(pose.fwd[1] ^ 2 + pose.fwd[3] ^ 2)
    local fx, fz = pose.fwd[1] / n, pose.fwd[3] / n
    local dx, dz = aim.x - pose.x, aim.z - pose.z
    local f, r = dx * fx + dz * fz, -dx * fz + dz * fx

    -- Sharp turns: spin on the spot, if this vehicle turns out to be able to.
    local err = math.deg(math.atan2(r, f))
    if drv.canSpin and cfg.pivot and not self.noSpin and math.abs(err) > (turning and 8 or 35) then
      if not turning then turning = { t = now, h = pose.heading } end
      if now - turning.t > 4000 then
        if math.abs(util.wrapDeg(pose.heading - turning.h)) < 6 then
          self.noSpin = true
          d.log("turning on the spot does not work here; using wide turns")
        end
        turning = { t = now, h = pose.heading }
      end
      stillSince = nil
      drv.spin(util.sign(err) * util.clamp(math.abs(err) / 70, 0.35, 0.8))
      return "running"
    end
    turning = nil

    if gap and gap <= cfg.standoff + 0.1 then
      drv.set(0, 0)
      if math.abs(speed) < 0.5 then recover(why) end
      return "running"
    end
    local L2 = math.max(4, f * f + r * r)
    local steer
    if f < 0 then steer = r < 0 and -1 or 1
    else steer = util.clamp(2 * r / L2 * drv.turnRadius, -1, 1) end

    local v = math.min(cfg.cruise, self.speedLimit or cfg.cruise) * (1 - 0.6 * math.abs(steer))
    if d.map.get(aim.x, aim.z) == terrain.UNKNOWN then v = math.min(v, cfg.unknownSpeed) end
    v = math.min(v, math.sqrt(2 * cfg.decel * math.max(0.2, dist - cfg.arrive * 0.5)))
    if gap then v = math.min(v, math.sqrt(2 * cfg.decel * math.max(0, gap - cfg.standoff)) * 0.8) end
    if gap and gap < cfg.standoff + stop then v = 0 end
    v = math.max(v, gap and gap < cfg.standoff + 0.5 and 0 or cfg.crawl)
    drv.cruise(v, pose.speed, steer)

    -- Stuck: asked to move, not shifting, but not moving
    if v > 0 and not drv.shifting and math.abs(speed) < 0.25 then
      stillSince = stillSince or now
      if now - stillSince > cfg.stuckMs then recover("stuck") end
    else
      stillSince = nil
      if self.retries > 0 and backing and (pose.x - backing.x) ^ 2 + (pose.z - backing.z) ^ 2 > 400 then self.retries, self.attempts = 0, 0 end
    end
    return "running"
  end

  return self
end

return M
