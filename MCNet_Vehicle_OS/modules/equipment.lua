-- Operator-armed cannon with optional player tracking and manual fire.
local poseLib = require("pose")
local util = require("util")
local M = {}

function M.new(cfg, log)
  local self = { armed = false, info = nil, ammo = {}, fault = nil }
  local firedAt

  -- Disarm. force also releases the mount when it was not armed.
  function self.safe(force)
    self.track(false)
    local was = self.armed
    self.armed = false
    if cfg.hw.cannon and (was or firedAt or force) then
      util.call(cfg.hw.cannon, "fire", false)
      util.call(cfg.hw.cannon, "setComputerControl", false)
    end
    firedAt = nil
  end

  local function need()
    if not cfg.hw.cannon then return false, "no cannon mount connected" end
    if not self.armed then return false, "equipment is not armed" end
    return true
  end

  function self.arm(on)
    if not on then self.safe() return true, "safe" end
    if not cfg.hw.cannon then return false, "no cannon mount connected" end
    local _, err = util.call(cfg.hw.cannon, "setComputerControl", true)
    if err then return false, err end
    self.armed = true
    log("equipment armed by operator")
    return true, "armed"
  end

  local scan
  function self.track(on)
    if on == false then
      scan, self.target, self.trackError = nil, nil, nil
      return true, "tracking off"
    end
    local ok, why = need()
    if not ok then return false, why end
    if on ~= true then return false, "expected tracking toggle" end
    if not cfg.hw.detector then return false, "no player detector" end
    scan, self.target, self.trackError = {}, nil, nil
    return true, "searching"
  end

  -- Detector range queries use shipyard coordinates. Measure from world pose.
  local function candidate(name, pose, dim)
    if type(name) ~= "string" or (cfg.aimIgnore or {})[name:lower()] then return end
    local p = util.call(cfg.hw.detector, "getPlayer", name)
    if type(p) ~= "table" or not (tonumber(p.x) and tonumber(p.y) and tonumber(p.z)) then return end
    if dim and p.dimension and dim ~= p.dimension then return end
    local d = (p.x-pose.x)^2 + (p.y-pose.y)^2 + (p.z-pose.z)^2
    if d >= 10^2 and d <= 128^2 then return p, d end
  end

  local function aim(yaw, pitch, target)
    local ok, why = need()
    if not ok then return false, why end
    if type(yaw) ~= "number" or type(pitch) ~= "number" or yaw ~= yaw or pitch ~= pitch then return false, "bad angles" end
    -- A change in shaft speed can silently drop computer control.
    if util.call(cfg.hw.cannon, "isComputerControl") == false then
      util.call(cfg.hw.cannon, "setComputerControl", true)
      log("cannon computer control restored")
    end
    -- Peripheral calls can yield while the operator cancels tracking.
    if not self.armed or target ~= self.target then return false, "cancelled" end
    local _, err = util.call(cfg.hw.cannon, "setTargetAngles", yaw, util.clamp(pitch, -90, 90))
    if err then return false, err end
    return true
  end

  function self.aim(yaw, pitch)
    self.track(false)
    return aim(yaw, pitch)
  end

  function self.follow(pose, locked)
    local session = scan
    if not session then return end
    local function stop(reason)
      if scan == session then self.track(false) self.trackError = reason end
    end
    if not self.armed or locked() then return stop("tracking locked") end
    if not self.info or not self.info.assembled then return stop("mount unavailable") end
    if not pose.ok or not pose.attitude then return stop("position unavailable") end
    local dim = cfg.hw.environment and util.call(cfg.hw.environment, "getDimension")
    local name, p = self.target
    if not name then
      local names = util.call(cfg.hw.detector, "getOnlinePlayers")
      if type(names) ~= "table" then return stop("detector unavailable") end
      local best
      for i, player in ipairs(names) do
        if scan ~= session or locked() or not pose.ok then return stop("tracking interrupted") end
        local _, d = candidate(player, pose, dim)
        if d and (not best or d < best or (d == best and player < name)) then
          name, best = player, d
        end
        if i % 20 == 0 then sleep(0.05) end
      end
    end
    -- Refresh the winner after a potentially slow scan. Keep this lock until lost.
    if name then p = candidate(name, pose, dim) end
    if scan ~= session then return end
    if locked() or not pose.ok or not pose.attitude then return stop("tracking interrupted") end
    if not p then self.target = nil return end
    self.target = name

    -- Transform the chest-height sight line into the ship's local Minecraft axes.
    local q = pose.q
    local x, y, z = poseLib.rotate({-q[1], -q[2], -q[3], q[4]},
      p.x - pose.x, p.y + 1 - pose.y, p.z - pose.z)
    local flat = math.sqrt(x*x + z*z)
    if flat < 0.01 then return stop("player overhead or below") end
    local ok, why = aim(math.deg(math.atan2(-x, z)), math.deg(math.atan2(y, flat)), name)
    if not ok then stop(why) end
  end

  function self.fire(expected)
    local ok, why = need()
    if not ok then return false, why end
    local info = util.call(cfg.hw.cannon, "getInfo")
    if not info or not info.assembled then return false, "cannon is not assembled" end
    if not self.armed or (scan and not self.target) or expected ~= self.target then
      return false, "check current target"
    end
    local _, err = util.call(cfg.hw.cannon, "fire", true)
    if err then return false, err end
    firedAt = util.now()
    log("fired by operator")
    return true
  end

  function self.assemble(on)
    self.track(false)
    local ok, why = need()
    if not ok then return false, why end
    local r, err = util.call(cfg.hw.cannon, "assemble", on and true or false)
    if err then return false, err end
    return r == (on and true or false), r and "assembled" or "not assembled"
  end

  -- Top up loose rounds only. A box item inside a chest is not an inventory.
  local function transfer(keep)
    local target = cfg.hw.cannonInput or cfg.hw.feeder
    if not target then return false, "no wired input" end
    local contents = util.call(target, "list")
    if not contents then return false, "input offline" end
    local have = 0
    for _, item in pairs(contents) do
      if M.isRound(item.name) then have = have + item.count end
    end
    self.feed = have
    local want = (keep or 64) - have
    if want <= 0 then return true, "already full" end
    local moved, seen, failed = 0, false, false
    for _, source in ipairs(cfg.hw.chests or {}) do
      if moved >= want then break end
      local items = util.call(source, "list")
      if not items then failed = true end
      for slot, item in pairs(items or {}) do
        if moved >= want then break end
        if M.isRound(item.name) then
          seen = true
          local count = util.call(source, "pushItems", target, slot, want - moved)
          if count then moved = moved + count else failed = true end
        end
      end
    end
    self.feed = have + moved
    if moved > 0 then return true, "moved " .. moved end
    if failed then return false, "transfer failed" end
    return false, seen and "full or rejected" or "no loose rounds"
  end

  function self.reload(keep)
    if self.loading then return false, "reload busy" end
    self.loading = true
    local ok, msg = transfer(keep)
    self.loading = false
    self.loadStatus = msg
    return ok, msg
  end

  -- Ends the trigger pulse. Call often.
  function self.tick()
    if firedAt and util.now() - firedAt > 300 then
      util.call(cfg.hw.cannon, "fire", false)
      firedAt = nil
    end
  end

  function self.update()
    self.fault = nil
    if cfg.hw.cannon then
      local info, err = util.call(cfg.hw.cannon, "getInfo")
      self.info = info
      if not info then self.fault = err or "no answer"
      elseif not info.assembled then self.fault = "not assembled"
      elseif self.armed and not info.computerControl then self.fault = "computer control lost"
      elseif (info.yawShaftSpeed or 0) == 0 and (info.pitchShaftSpeed or 0) == 0 then self.fault = "no shaft power" end
    end
    -- Loading is not firing: this runs whether or not the equipment is armed.
    if not (cfg.hw.cannonInput or cfg.hw.feeder) then
      self.feed, self.loadStatus = nil, nil
    elseif cfg.autoReload then self.reload(32) end
    local ammo, total = {}, 0
    for _, chest in ipairs(cfg.hw.chests or {}) do
      for _, item in pairs(util.call(chest, "list") or {}) do
        if M.isAmmo(item.name) then ammo[item.name] = (ammo[item.name] or 0) + item.count total = total + item.count end
      end
    end
    self.ammo, self.total = ammo, total
  end

  function self.report()
    local i = self.info
    return { tracking = scan ~= nil, target = self.target, trackError = self.trackError, armed = self.armed, fault = self.fault, ammo = self.ammo, n = self.total, fitted = cfg.hw.cannon ~= nil,
      boxes = cfg.hw.ammoBoxes, loadStatus = self.loadStatus, direct = cfg.hw.cannonInput ~= nil, feeder = cfg.hw.feeder ~= nil, feed = self.feed,
      i = i and { a = i.assembled, cc = i.computerControl, y = i.yaw, p = i.pitch, ty = i.targetYaw, tp = i.targetPitch,
        ys = i.yawShaftSpeed, ps = i.pitchShaftSpeed } or nil }
  end
  return self
end

-- What an autocannon breech accepts (AutocannonAmmoItem in Create Big Cannons).
M.ROUNDS = { ["createbigcannons:autocannon_cartridge"] = true, ["createbigcannons:machine_gun_round"] = true }
function M.isRound(name) return M.ROUNDS[name] or false end

function M.isAmmo(name)
  if (name or ""):find("empty", 1, true) then return false end
  for _, k in ipairs { "cartridge", "round", "shell", "ammo", "charge", "shot" } do
    if (name or ""):find(k, 1, true) then return true end
  end
  return false
end

return M
