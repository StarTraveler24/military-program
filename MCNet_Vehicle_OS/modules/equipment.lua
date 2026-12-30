-- Cannon mount diagnostics and operator-only controls.
-- Nothing here ever aims or fires on its own. Every action needs the system
-- armed by an operator, and it disarms on stop, link loss or autonomous driving.
local util = require("util")
local M = {}

function M.new(cfg, log)
  local self = { armed = false, info = nil, ammo = {}, fault = nil }
  local firedAt

  -- Disarm. force also releases the mount when it was not armed.
  function self.safe(force)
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

  function self.aim(yaw, pitch)
    local ok, why = need()
    if not ok then return false, why end
    if type(yaw) ~= "number" or type(pitch) ~= "number" or yaw ~= yaw or pitch ~= pitch then return false, "bad angles" end
    -- A change in shaft speed can silently drop computer control.
    if util.call(cfg.hw.cannon, "isComputerControl") == false then
      util.call(cfg.hw.cannon, "setComputerControl", true)
      log("cannon computer control restored")
    end
    local _, err = util.call(cfg.hw.cannon, "setTargetAngles", yaw, util.clamp(pitch, -90, 90))
    if err then return false, err end
    return true
  end

  function self.fire()
    local ok, why = need()
    if not ok then return false, why end
    local info = util.call(cfg.hw.cannon, "getInfo")
    if not info or not info.assembled then return false, "cannon is not assembled" end
    local _, err = util.call(cfg.hw.cannon, "fire", true)
    if err then return false, err end
    firedAt = util.now()
    log("fired by operator")
    return true
  end

  function self.assemble(on)
    local ok, why = need()
    if not ok then return false, why end
    local r, err = util.call(cfg.hw.cannon, "assemble", on and true or false)
    if err then return false, err end
    return r == (on and true or false), r and "assembled" or "not assembled"
  end

  -- Move ammunition from the chests into the mount named in cfg.ammoTarget.
  function self.reload(count)
    local target = cfg.hw.ammoTarget or cfg.hw.compactCannon
    if not target then return false, "no ammunition target set" end
    local moved = 0
    count = count or 64
    for _, chest in ipairs(cfg.hw.chests or {}) do
      for slot, item in pairs(util.call(chest, "list") or {}) do
        if moved >= count then break end
        if M.isAmmo(item.name) then moved = moved + (util.call(chest, "pushItems", target, slot, count - moved) or 0) end
      end
    end
    return moved > 0, moved > 0 and ("moved " .. moved) or "nothing moved"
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
    return { armed = self.armed, fault = self.fault, ammo = self.ammo, n = self.total, fitted = cfg.hw.cannon ~= nil,
      compact = cfg.hw.compactCannon ~= nil,
      i = i and { a = i.assembled, cc = i.computerControl, y = i.yaw, p = i.pitch, ty = i.targetYaw, tp = i.targetPitch,
        ys = i.yawShaftSpeed, ps = i.pitchShaftSpeed } or nil }
  end
  return self
end

function M.isAmmo(name)
  for _, k in ipairs { "cartridge", "round", "shell", "ammo", "charge", "shot" } do
    if (name or ""):find(k, 1, true) then return true end
  end
  return false
end

return M
