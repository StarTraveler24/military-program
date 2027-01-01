-- Optical Sensors: obstacle ahead or behind, drop-offs, and map building.
--
-- cfg.sensors = { { name, dir = "front"|"rear"|"down", f, u, r, base }, ... }
-- f,u,r: block offset from the vehicle reference point (forward, up, right), which
-- is the centre of the wheels at the height of the Navigation Table.
-- base (down only): distance to the ground when parked on level ground.
local util = require("util")
local terrain = require("terrain_mapping")
local M = {}

local VEC = { front = { 1, 0, 0 }, rear = { -1, 0, 0 }, down = { 0, -1, 0 } }

function M.new(cfg, pose, map)
  local self = { readings = {} }
  local lastCell

  function self.count(dir)
    local n = 0
    for _, s in ipairs(cfg.sensors) do
      if s.dir == dir and peripheral.isPresent(s.name) then n = n + 1 end
    end
    return n
  end
  function self.has(dir) return self.count(dir) > 0 end

  function self.configure()
    local jobs = {}
    for _, s in ipairs(cfg.sensors) do jobs[#jobs + 1] = function() util.call(s.name, "setRange", 15) end end
    util.all(jobs)
  end

  -- Height of the ground the vehicle stands on.
  local function floorY() return pose.y - cfg.tableHeight end

  -- One ray sees one column. Assume a hazard is a few blocks wide, unless that
  -- ground is already known.
  local function widen(x, z, y, class)
    for k = -4, 4 do
      local px, pz = x + pose.right[1] * k, z + pose.right[3] * k
      if map.get(px, pz) == terrain.UNKNOWN then map.put(px, pz, class, y) end
    end
  end

  function self.update()
    for _, s in ipairs(cfg.sensors) do
      local hit = util.call(s.name, "hasHit")
      local dist = util.call(s.name, "getDistance")
      local block = hit and util.call(s.name, "getBlock") or nil
      local r = { dir = s.dir, hit = hit, dist = dist, block = block, t = util.now(), name = s.name }
      r.ok = hit ~= nil and dist ~= nil
      self.readings[s.name] = r
      if r.ok and pose.ok then
        local v = VEC[s.dir]
        local x, y, z = pose.point(s.f + v[1] * dist, s.u + v[2] * dist, s.r + v[3] * dist)
        if s.dir == "down" then
          if not hit or dist - s.base > cfg.nav.maxDrop then
            r.bad = "drop ahead"
            map.put(x, z, terrain.DROP, y)
            widen(x, z, y, terrain.DROP)
          elseif terrain.isLiquid(block) then
            r.bad = "liquid ahead"
            map.put(x, z, terrain.WATER, y)
            widen(x, z, y, terrain.WATER)
          elseif s.base - dist > cfg.nav.maxStep + 0.4 then
            r.bad = "step too high"
            map.put(x, z, terrain.OBSTACLE, y)
          else map.put(x, z, terrain.GROUND, math.floor(y - 0.1)) end
        elseif hit then
          -- Hitting low ground while nose-down is not an obstacle.
          if y - floorY() > cfg.nav.maxStep + 0.3 then
            r.wall = true
            local ox, oz = x + pose.fwd[1] * 0.2 * v[1], z + pose.fwd[3] * 0.2 * v[1]
            map.put(ox, oz, terrain.OBSTACLE, y)
            widen(ox, oz, y, terrain.OBSTACLE)
          end
        end
      end
    end
    -- Ground under the hull is known to be drivable.
    if pose.ok and math.abs(pose.pitch) < 15 and math.abs(pose.roll) < 15 then
      local c = math.floor(pose.x) .. "," .. math.floor(pose.z)
      if c ~= lastCell then
        lastCell = c
        local y = math.floor(floorY() - 0.5)
        for f = -4, 4, 1 do
          for r = -3, 3, 1 do
            local x, _, z = pose.point(f, 0, r)
            local class, old = map.get(x, z)
            if class ~= terrain.GROUND or math.abs(old - y) > 1 then map.put(x, z, terrain.GROUND, y) end
          end
        end
      end
    end
  end

  -- Clear distance ahead of the hull, and the reason. nil = nothing in range.
  function self.ahead()
    local best, why
    for _, s in ipairs(cfg.sensors) do
      local r = self.readings[s.name]
      if s.dir == "front" or s.dir == "down" then
        if not r or not r.ok or util.now() - r.t > 1500 then return 0, "sensor " .. s.name .. " lost" end
        if s.dir == "front" and r.wall then
          local g = r.dist - 0.5 - (s.noseGap or 0)
          if not best or g < best then best, why = g, "obstacle ahead" end
        elseif s.dir == "down" and r.bad then best, why = 0, r.bad end
      end
    end
    return best, why
  end

  -- Something ahead that is expected to move away: wait for it, do not back off.
  local waitFor
  function self.block(why) waitFor = why and { why = why, t = util.now() } or nil end
  function self.waiting() return waitFor and util.now() - waitFor.t < 3000 and waitFor.why or nil end

  function self.blockedBehind()
    for _, s in ipairs(cfg.sensors) do
      local r = self.readings[s.name]
      if s.dir == "rear" and (not r or not r.ok or util.now() - r.t > 1500 or
          (r.wall and r.dist < 2.5)) then return true end
    end
    return false
  end

  return self
end

return M
