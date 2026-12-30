-- Automatic refuelling and range estimates based on measured consumption.
local util = require("util")
local store = require("persistence")
local M = {}

-- From the pack's petrochem diesel_engine_fuel recipes. Gasoline and kerosene
-- are for the small engine and will not run the medium (diesel) engine.
M.DIESEL = { ["petrochem:diesel"] = true, ["petrochem:flowing_diesel"] = true,
  ["petrochem:fuel_oil"] = true, ["petrochem:petroleum"] = true }
M.ENGINE_CAPACITY = 4000      -- mB, from the medium engine block

local function level(name)
  local t = util.call(name, "tanks")
  if type(t) ~= "table" then return nil end
  local total, fluid = 0, nil
  for _, f in pairs(t) do
    if type(f) == "table" and (f.amount or 0) > 0 then total, fluid = total + f.amount, f.name end
  end
  return total, fluid
end
M.level = level

function M.new(cfg, log)
  local self = { rate = store.load("fuel.dat", {}).rate, status = "starting" }
  local samples, engineRunning = {}, false

  function self.update(speed)
    local hw = cfg.hw
    local engine, engFluid = level(hw.engine)
    local main, fluid, wrong = 0, nil, nil
    local feeds = {}
    for _, n in ipairs(hw.tanks or {}) do
      local a, f = level(n)
      if a and a > 0 then
        if cfg.fuel.fluids[f] then main, fluid = main + a, f feeds[#feeds + 1] = { n = n, f = f }
        else wrong = f end
      end
    end
    self.engine, self.main, self.fluid, self.wrong = engine, main, fluid or engFluid, wrong
    self.moved = 0
    if not hw.engine then self.status = "no engine connected"
    elseif not engine then self.status = "engine not answering"
    else
      -- Never mix: the engine tank must be empty or hold the same fluid.
      if engine < cfg.fuel.engineLow then
        local ok
        for _, t in ipairs(feeds) do
          if engFluid == nil or engFluid == t.f then
            ok = true
            local n, err = util.call(t.n, "pushFluid", hw.engine, cfg.fuel.engineFill - engine, t.f)
            if n then
              self.moved = self.moved + n
              if n > 0 then break end
            else self.transferError = err end
          end
        end
        self.status = self.moved > 0 and "refuelling"
          or (#feeds == 0 and (wrong and "wrong fuel: " .. wrong or "no fuel in tank"))
          or (not ok and "engine holds " .. tostring(engFluid)) or "transfer failed"
      else self.status = "ok" end
    end

    -- Consumption from the fall in total fuel; a rise means someone refilled.
    local total = (engine or 0) + main
    local now = util.now()
    local last = samples[#samples]
    if last and total > last.v then samples = {} end
    if engine then samples[#samples + 1] = { t = now, v = total } end
    while #samples > 2 and now - samples[1].t > 300000 do table.remove(samples, 1) end
    local first = samples[1]
    if first and now - first.t > 45000 and first.v - total >= 3 then
      self.rate = (first.v - total) / ((now - first.t) / 1000)      -- mB per second
      if not self.savedAt or now - self.savedAt > 120000 then
        self.savedAt = now
        store.save("fuel.dat", { rate = self.rate })
      end
    end
    self.total = engine and total or nil
    self.capacity = math.max(cfg.fuel.capacity or 0, total)
    if total > (cfg.fuel.capacity or 0) then cfg.fuel.capacity = total self.capacityLearned = true end
    self.percent = self.capacity > 0 and math.floor(total / self.capacity * 100) or 0
    if self.rate and self.rate > 0 then
      self.runtime = total / self.rate
      if speed and math.abs(speed) > 1 then self.avg = (self.avg or math.abs(speed)) * 0.95 + math.abs(speed) * 0.05 end
      self.range = self.runtime * (self.avg or cfg.nav.cruise * 0.7)
    end
    self.low = self.total ~= nil and (self.percent <= cfg.fuel.reserve)
    self.empty = self.total ~= nil and self.total <= 0
  end

  -- Can it get home? distance in blocks; nil = unknown.
  function self.canReach(distance)
    if not self.range then return nil end
    return self.range > distance * 1.6 + 50
  end

  function self.report()
    return { e = self.engine, m = self.main, p = self.percent, c = self.capacity, f = self.fluid, r = self.rate,
      rt = self.runtime, rg = self.range, s = self.status, low = self.low }
  end
  return self
end

return M
