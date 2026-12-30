-- Shared helpers.
local M = {}

function M.now() return os.epoch("utc") end
function M.clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
function M.round(v) return math.floor(v + 0.5) end
function M.sign(v) return v > 0 and 1 or (v < 0 and -1 or 0) end

function M.wrapDeg(a)
  a = (a + 180) % 360 - 180
  return a
end

-- Peripheral call that never throws. Returns nil, err on failure.
function M.call(name, method, ...)
  if not name then return nil, "not fitted" end
  local r = table.pack(pcall(peripheral.call, name, method, ...))
  if not r[1] then
    if tostring(r[2]) == "Terminated" then error("Terminated", 0) end
    return nil, tostring(r[2])
  end
  return table.unpack(r, 2, r.n)
end

-- Run functions side by side. Setters on most peripherals wait one server
-- tick each, so six wheels in sequence would cost 0.3 s; together they cost one tick.
function M.all(fns)
  if #fns == 0 then return end
  parallel.waitForAll(table.unpack(fns))
end

function M.copy(t)
  if type(t) ~= "table" then return t end
  local r = {}
  for k, v in pairs(t) do r[k] = M.copy(v) end
  return r
end

-- Fill missing keys in t from defaults, recursively.
function M.defaults(t, d)
  for k, v in pairs(d) do
    if t[k] == nil then t[k] = M.copy(v)
    elseif type(t[k]) == "table" and type(v) == "table" then M.defaults(t[k], v) end
  end
  return t
end

function M.set(list)
  local s = {}
  for _, v in ipairs(list) do s[v] = true end
  return s
end

return M
