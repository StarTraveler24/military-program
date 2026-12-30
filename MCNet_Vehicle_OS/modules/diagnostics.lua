-- Alarms, readiness checks and the hardware report.
local util = require("util")
local store = require("persistence")
local M = {}

function M.new()
  local self = { alarms = {}, recent = {} }
  function self.log(msg)
    store.log(msg)
    self.recent[#self.recent + 1] = os.date("!%H:%M ") .. msg
    if #self.recent > 12 then table.remove(self.recent, 1) end
  end
  -- Raise or clear a named alarm. level: "warn" or "crit".
  function self.set(id, msg, level)
    local a = self.alarms[id]
    if msg then
      if not a or a.msg ~= msg then
        if not a then self.log((level == "crit" and "ALARM " or "warning ") .. msg) end
        self.alarms[id] = { msg = msg, level = level or "warn", t = a and a.t or util.now() }
      end
    elseif a then
      self.log("cleared: " .. a.msg)
      self.alarms[id] = nil
    end
  end
  function self.list()
    local out = {}
    for id, a in pairs(self.alarms) do out[#out + 1] = { id = id, msg = a.msg, level = a.level } end
    table.sort(out, function(a, b) if a.level ~= b.level then return a.level == "crit" end return a.id < b.id end)
    return out
  end
  return self
end

-- Text report of every peripheral and its methods.
function M.report(found, all)
  local out = { "MCNet hardware report, computer " .. os.getComputerID(), "" }
  for role, l in pairs(found) do
    if #l > 0 then out[#out + 1] = ("%-12s %s"):format(role, table.concat(l, ", ")) end
  end
  table.sort(out, function(a, b) return a < b end)
  for _, p in ipairs(all) do
    out[#out + 1] = ""
    out[#out + 1] = p.name .. "  [" .. table.concat(p.types, ", ") .. "]"
    table.sort(p.methods)
    out[#out + 1] = "  " .. table.concat(p.methods, ", ")
  end
  return table.concat(out, "\n")
end

return M
