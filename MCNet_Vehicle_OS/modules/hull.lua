-- Compare occupied scanner-relative cells. Block states, names and cargo may
-- change without hull damage. Only assembled scans belong in this comparison.
local store = require("persistence")
local util = require("util")
local M = {}

local function snapshot(blocks)
  if type(blocks) ~= "table" then return end
  local cells, list = {}, {}
  for _, b in ipairs(blocks) do
    if type(b) ~= "table" or type(b.name) ~= "string" or
       not (tonumber(b.x) and tonumber(b.y) and tonumber(b.z)) then return end
    local x, y, z = util.round(b.x), util.round(b.y), util.round(b.z)
    if math.abs(x) > 8 or math.abs(y) > 8 or math.abs(z) > 8 then return end
    local id = ((x + 8) * 17 + y + 8) * 17 + z + 8
    if not cells[id] and not b.name:match("[:_]air$") and b.name ~= "air" then
      cells[id] = true
      list[#list + 1] = id
    end
  end
  if #list > 0 then return cells, list end
end

function M.new(diag)
  local self = {}
  local base = store.load("hull.dat")
  local previous
  function self.update(scanner, parked)
    if not scanner and not base then return end
    local cells, list = snapshot(util.call(scanner, "scanBlocks", 8))
    if not cells then
      previous = nil
      diag.set("scan", "Hull scan unavailable", "warn")
      return
    end
    if base and scanner ~= base.scanner then
      previous = nil
      diag.set("scan", "Scanner changed: check hull reference", "warn")
      return
    end
    diag.set("scan")
    if not base then
      if not parked then previous = nil return end
      if previous and previous.scanner == scanner and #previous.list == #list then
        local same = true
        for _, id in ipairs(list) do if not previous.cells[id] then same = false break end end
        if same then
          local ref = { scanner = scanner, list = list }
          if store.save("hull.dat", ref) then
            base = ref
            diag.log("Hull reference saved: " .. #list .. " blocks")
          else diag.set("scan", "Cannot save hull reference", "warn") end
        end
      end
      previous = { cells = cells, list = list, scanner = scanner }
      return
    end
    local missing, confirmed = 0, 0
    for _, id in ipairs(base.list) do
      if not cells[id] then
        missing = missing + 1
        if previous and not previous.cells[id] then confirmed = confirmed + 1 end
      end
    end
    previous = { cells = cells }
    -- A new missing cell must not mask damage confirmed in the same scan.
    -- Keep prior warnings while a new reading is still ambiguous.
    if confirmed < missing and confirmed <= (self.loss or 0) * #base.list then return end
    self.loss = confirmed / #base.list
    local action = self.loss >= 0.20 and "pause" or self.loss >= 0.05 and "crawl" or "inspect"
    diag.set("hull", confirmed > 0 and ("Hull: %d/%d missing - %s"):format(confirmed, #base.list, action) or nil,
      self.loss >= 0.20 and "crit" or "warn")
  end
  return self
end
return M
