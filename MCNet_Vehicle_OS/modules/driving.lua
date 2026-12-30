-- Wheels, gearshift relays and brakes.
--
-- From the Offroad wheel code: drive force is scaled by (1 - brake), and brake
-- force rises with brake. So partial brake is the throttle, full brake removes
-- all drive, and no separate engine throttle is needed.
-- A positive steering value turns the vehicle right when applied to an axle
-- ahead of the turning centre, and left when applied behind it.
local util = require("util")
local M = {}

-- Kinetic speed sign that pushes the vehicle forward for each forward axis.
M.forwardSign = { ["-x"] = 1, ["+x"] = -1, ["+z"] = 1, ["-z"] = -1 }
M.MAX_ANGLE = 30

function M.new(cfg, layout)
  local self = {
    throttle = 0, steer = 0, parked = true, pivot = 0,
    dir = nil, shifting = nil, layout = layout, faults = {}, steerNow = 0,
  }
  local cache, lastFull = {}, 0
  local maxF = 0.1
  for _, w in ipairs(layout) do maxF = math.max(maxF, w.f) end

  -- cfg.gears = { { relay, side, wheels = { [wheel] = forwardOn } }, ... }
  -- forwardOn: relay output level that makes that wheel push the vehicle forward.
  local map, sideOf = {}, {}
  self.canSpin = true
  for _, g in ipairs(cfg.gears) do
    for w, on in pairs(g.wheels) do map[w] = { relay = g.relay, side = g.side, forwardOn = on, key = "gear " .. g.relay .. g.side } end
  end
  for _, w in ipairs(layout) do
    local m = map[w.name]
    if m then
      -- One gearshift shared by both sides cannot counter-rotate them.
      if sideOf[m.key] and sideOf[m.key] ~= (w.r < 0) then self.canSpin = false end
      sideOf[m.key] = w.r < 0
    end
  end
  self.map = map

  function self.ready()
    if #layout == 0 then return false, "no wheels found" end
    for _, w in ipairs(layout) do
      if not map[w.name] then return false, w.label .. " wheel has no direction relay: run calibration" end
      if not peripheral.isPresent(map[w.name].relay) then return false, map[w.name].relay .. " is missing" end
      if not peripheral.isPresent(w.name) then return false, w.name .. " is missing" end
    end
    return true
  end

  self.turnRadius = maxF / math.tan(math.rad(M.MAX_ANGLE))

  -- Steering value for each wheel so that all axles turn about one point.
  function self.steering(s)
    local out = {}
    for _, w in ipairs(layout) do
      local v = 0
      if s ~= 0 then
        local R = self.turnRadius / s                      -- signed; + is to the right
        local lever = R - w.r
        if math.abs(lever) < 1 then lever = util.sign(lever == 0 and s or lever) end
        v = util.clamp(math.deg(math.atan(w.f / lever)) / M.MAX_ANGLE, -1, 1)
      end
      if cfg.invertSteer[w.name] then v = -v end
      out[w.name] = util.clamp(v + (cfg.trim[w.name] or 0), -1, 1)
    end
    return out
  end

  -- throttle -1..1, steer -1..1 (right positive)
  function self.set(throttle, steer)
    self.parked, self.pivot = false, 0
    self.throttle, self.steer = util.clamp(throttle, -1, 1), util.clamp(steer, -1, 1)
  end
  -- Turn on the spot by driving the two sides in opposite directions.
  function self.spin(amount)
    if not self.canSpin then self.set(0, 0) return end
    self.parked = false
    self.pivot, self.throttle, self.steer = util.clamp(amount, -1, 1), math.abs(amount), 0
  end
  function self.park() self.parked, self.throttle, self.steer, self.pivot = true, 0, 0, 0 end

  -- Hold a target speed (blocks/s, signed) using the measured one.
  function self.cruise(target, speed, steer)
    if math.abs(target) < 0.05 then self.set(0, steer) return end
    local top = math.max(1, cfg.topSpeed)
    local t = math.abs(target) / top
    if speed then t = t + 0.35 * (math.abs(target) - speed * util.sign(target)) end
    t = util.clamp(t, 0, 1)
    self.set(t * util.sign(target), steer)
    if t == 0 then self.throttle = 1e-6 * util.sign(target) end   -- keep the gear, brakes on
  end

  local function pattern()
    if self.pivot ~= 0 then return self.pivot > 0 and "R" or "L" end
    if self.throttle > 0 then return "F" elseif self.throttle < 0 then return "B" end
  end
  local function wheelDir(w, p)
    if p == "F" then return 1 elseif p == "B" then return -1 end
    return (w.r < 0) == (p == "R") and 1 or -1       -- spin right: left side forward
  end

  local function push(key, value, fn, jobs)
    if cache[key] ~= value then
      jobs[#jobs + 1] = function()
        local ok, err = pcall(fn)
        if ok then cache[key] = value self.faults[key] = nil
        else
          if tostring(err) == "Terminated" then error(err, 0) end
          cache[key] = nil self.faults[key] = tostring(err)
        end
      end
    end
  end

  -- Apply the current command. speed may be nil. dt in seconds.
  function self.step(speed, dt)
    local now = util.now()
    if now - lastFull > 2000 then cache, lastFull = {}, now end    -- reassert regularly
    local jobs = {}
    local want = not self.parked and pattern() or nil
    if want and want ~= self.dir then
      local s = self.shifting
      if not s or s.to ~= want then s = { to = want, t = now } self.shifting = s end
      if not s.moved then
        local waited = now - s.t
        if (speed and math.abs(speed) < 0.4 and waited > 250) or waited > (speed and 4000 or 1500) then
          s.moved = now
          for _, w in ipairs(layout) do
            local m = map[w.name]
            if m then
              local on = (wheelDir(w, want) > 0) == m.forwardOn
              push(m.key, on, function() peripheral.call(m.relay, "setOutput", m.side, on) end, jobs)
            end
          end
        end
      elseif now - s.moved > 350 then
        self.dir, self.shifting = want, nil
      end
    elseif not want or want == self.dir then
      self.shifting = nil
      if self.dir then                                     -- keep relays asserted
        for _, w in ipairs(layout) do
          local m = map[w.name]
          if m then
            local on = (wheelDir(w, self.dir) > 0) == m.forwardOn
            push(m.key, on, function() peripheral.call(m.relay, "setOutput", m.side, on) end, jobs)
          end
        end
      end
    end

    local brake = 1
    if want and not self.shifting then brake = 1 - math.abs(self.throttle) end
    local maxStep = cfg.steerRate * dt
    self.steerNow = self.steerNow + util.clamp(self.steer - self.steerNow, -maxStep, maxStep)
    local angles = self.steering(self.steerNow)
    for _, w in ipairs(layout) do
      local b = util.round(util.clamp(brake + (brake < 1 and cfg.brakeBias[w.name] or 0), 0, 1) * 15) / 15
      push("brake " .. w.name, b, function() peripheral.call(w.name, "setBrake", b) end, jobs)
      local a = util.round(angles[w.name] * 15) / 15
      push("steer " .. w.name, a, function() peripheral.call(w.name, "setSteering", a) end, jobs)
    end
    self.brake = brake
    util.all(jobs)
  end

  -- Brakes on now, ignoring caches. Used by emergency stop and crash handling.
  function self.slam()
    self.park()
    self.shifting, self.dir = nil, nil
    local jobs = {}
    for _, w in ipairs(layout) do
      jobs[#jobs + 1] = function() util.call(w.name, "setBrake", 1) end
    end
    util.all(jobs)
    cache = {}
  end

  function self.telemetry()
    local out, over = {}, false
    local want = M.forwardSign[cfg.forward]
    for _, w in ipairs(layout) do
      local n = w.name
      local rpm = util.call(n, "getSpeed")
      local e = {
        label = w.label, name = n, rpm = rpm,
        spin = util.call(n, "getAngularVelocity"),
        tire = util.call(n, "hasTire"), lifted = util.call(n, "isLiftedUp"),
        ext = util.call(n, "getExtension"), brake = util.call(n, "getBrake"),
        steer = util.call(n, "getSteering"), grip = util.call(n, "getTouchingFriction"),
      }
      if util.call(n, "isOverstressed") then over = true e.over = true end
      if rpm == nil then e.fault = "disconnected"
      elseif not e.tire then e.fault = "no tire"
      elseif e.over then e.fault = "overstressed"
      elseif rpm == 0 then e.fault = "no power"
      elseif self.dir and not self.shifting and map[n] and util.sign(rpm) ~= want * wheelDir(w, self.dir) then
        e.fault = "turning the wrong way"
      end
      out[#out + 1] = e
    end
    return out, over
  end

  return self
end

return M
