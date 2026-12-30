-- Vehicle operating states and which changes between them are allowed.
local util = require("util")
local M = {}

local ANY = { "PARKED", "EMERGENCY_STOP" }
M.allowed = {
  PARKED = { "MANUAL", "NAVIGATE", "PATROL", "RETURN_TO_BASE", "PAUSED", "MAINTENANCE" },
  MANUAL = { "NAVIGATE", "PATROL", "RETURN_TO_BASE", "PAUSED" },
  NAVIGATE = { "MANUAL", "PATROL", "RETURN_TO_BASE", "PAUSED", "RECOVERY" },
  PATROL = { "MANUAL", "NAVIGATE", "RETURN_TO_BASE", "PAUSED", "RECOVERY" },
  RETURN_TO_BASE = { "MANUAL", "NAVIGATE", "PATROL", "PAUSED", "RECOVERY" },
  RECOVERY = { "MANUAL", "NAVIGATE", "PATROL", "RETURN_TO_BASE", "PAUSED" },
  PAUSED = { "MANUAL", "NAVIGATE", "PATROL", "RETURN_TO_BASE", "MAINTENANCE" },
  MAINTENANCE = {},
  EMERGENCY_STOP = {},          -- leaves only through clear()
}
M.AUTO = util.set { "NAVIGATE", "PATROL", "RETURN_TO_BASE", "RECOVERY" }
M.MOVING = util.set { "MANUAL", "NAVIGATE", "PATROL", "RETURN_TO_BASE", "RECOVERY" }

local sets = {}
for k, l in pairs(M.allowed) do
  sets[k] = util.set(l)
  if k ~= "EMERGENCY_STOP" then for _, s in ipairs(ANY) do sets[k][s] = true end end
end

-- onChange(new, old, why)
function M.new(onChange)
  local self = { name = "PARKED", since = util.now(), why = "startup" }
  local function go(s, why)
    local old = self.name
    self.name, self.since, self.why = s, util.now(), why
    onChange(s, old, why)
  end
  function self.to(s, why)
    if s == self.name then self.why = why return true end
    if not sets[self.name][s] then return false, self.name .. " cannot change to " .. s end
    go(s, why)
    return true
  end
  function self.estop(why)
    if self.name ~= "EMERGENCY_STOP" then go("EMERGENCY_STOP", why) end
  end
  function self.clear(why)
    if self.name ~= "EMERGENCY_STOP" then return false, "not in emergency stop" end
    go("PARKED", why)
    return true
  end
  function self.auto() return M.AUTO[self.name] or false end
  function self.moving() return M.MOVING[self.name] or false end
  return self
end

return M
