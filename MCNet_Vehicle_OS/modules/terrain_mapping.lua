-- Shared ground map: 16x16 tiles of ground height and surface class.
--
-- Sources: Optical Sensor hits, the ground the vehicle has driven over, and
-- Geo Scanner surveys made by the scout turtle. A Geo Scanner mounted on an
-- assembled vehicle only sees the vehicle itself, so it cannot be a source.
local util = require("util")
local store = require("persistence")
local M = {}

M.UNKNOWN, M.GROUND, M.OBSTACLE, M.WATER, M.DROP = 0, 1, 2, 3, 4
local MAX_TILES = 500

local function key(tx, tz) return tx .. "_" .. tz end

function M.pack(cells)
  local out = {}
  for i = 1, 256 do
    local v = cells[i] or 0
    out[i] = string.char(math.floor(v / 256), v % 256)
  end
  return table.concat(out)
end

function M.unpack(data)
  if type(data) ~= "string" or #data ~= 512 then return nil end
  local cells = {}
  for i = 1, 256 do
    local a, b = data:byte(i * 2 - 1, i * 2)
    cells[i] = a * 256 + b
  end
  return cells
end

function M.new(dir)
  local self = { count = 0, version = 0 }
  local tiles, clock = {}, 0
  dir = dir or "map"

  for _, f in ipairs(store.list(dir)) do
    local tx, tz = f:match("^(%-?%d+)_(%-?%d+)$")
    local cells = tx and M.unpack(store.loadRaw(dir .. "/" .. f))
    if cells then
      tiles[f] = { x = tonumber(tx), z = tonumber(tz), c = cells, used = 0 }
      self.count = self.count + 1
    end
  end

  local function tile(tx, tz, create)
    local k = key(tx, tz)
    local t = tiles[k]
    if not t and create then
      if self.count >= MAX_TILES then
        local oldK, old
        for kk, v in pairs(tiles) do if not old or v.used < old.used then oldK, old = kk, v end end
        tiles[oldK] = nil
        store.delete(dir .. "/" .. oldK)
        self.count = self.count - 1
      end
      t = { x = tx, z = tz, c = {}, used = clock }
      tiles[k] = t
      self.count = self.count + 1
    end
    return t
  end

  function self.get(x, z)
    x, z = math.floor(x), math.floor(z)
    local t = tiles[key(math.floor(x / 16), math.floor(z / 16))]
    local v = t and t.c[(z % 16) * 16 + x % 16 + 1] or 0
    if v == 0 then return 0 end
    return math.floor(v / 1024), v % 1024 - 128
  end

  function self.put(x, z, class, y)
    x, z = math.floor(x), math.floor(z)
    y = util.clamp(math.floor(y or 0), -128, 895)
    local t = tile(math.floor(x / 16), math.floor(z / 16), true)
    local i, v = (z % 16) * 16 + x % 16 + 1, class * 1024 + y + 128
    clock = clock + 1
    t.used = clock
    if t.c[i] ~= v then
      t.c[i], t.dirty, t.unsaved = v, true, true
      self.version = self.version + 1
    end
  end

  -- Up to n changed tiles, ready to send.
  function self.takeDirty(n)
    local out = {}
    for _, t in pairs(tiles) do
      if #out >= n then break end
      if t.dirty then
        t.dirty = false
        out[#out + 1] = { x = t.x, z = t.z, d = M.pack(t.c) }
      end
    end
    return out
  end

  function self.export(tx, tz)
    local t = tiles[key(tx, tz)]
    return t and { x = tx, z = tz, d = M.pack(t.c) }
  end

  -- Merge a received tile. Known cells overwrite, unknown cells never erase.
  -- Returns true if anything changed.
  function self.merge(msg)
    if type(msg) ~= "table" or type(msg.x) ~= "number" or type(msg.z) ~= "number" then return false end
    local cells = M.unpack(msg.d)
    if not cells then return false end
    local t, changed = tile(math.floor(msg.x), math.floor(msg.z), true), false
    clock = clock + 1
    t.used = clock
    for i = 1, 256 do
      if cells[i] ~= 0 and t.c[i] ~= cells[i] then t.c[i] = cells[i] changed = true end
    end
    if changed then t.unsaved = true self.version = self.version + 1 end
    return changed
  end

  function self.flush(n)
    local done = 0
    for k, t in pairs(tiles) do
      if t.unsaved then
        if not store.saveRaw(dir .. "/" .. k, M.pack(t.c)) then return false end
        t.unsaved = false
        done = done + 1
        if done >= (n or 8) then break end
      end
    end
    return true
  end

  return self
end

local PASS = { "air", "short_grass", "tall_grass", "grass", "fern", "large_fern", "dandelion", "poppy", "snow",
  "torch", "rail", "flower", "sapling", "mushroom", "seagrass", "dead_bush", "carpet", "button", "tulip",
  "orchid", "allium", "bluet", "daisy", "cornflower", "lily_of_the_valley", "sugar_cane", "vine", "roots" }
local HAZARD = { "water", "lava", "magma" }

local function short(n) return (n or ""):gsub("^.-:", "") end
local passable = {}
local function isPass(n)
  local s = short(n)
  if passable[s] == nil then
    local r = false
    for _, p in ipairs(PASS) do if s == p then r = true end end
    if s:find("tulip") or s:find("flower") and not s:find("flowering") or s:find("carpet") and s:find("moss") == nil then r = true end
    passable[s] = r
  end
  return passable[s]
end
function M.isLiquid(n)
  local s = short(n)
  for _, h in ipairs(HAZARD) do if s:find(h) == 1 or s == "flowing_" .. h then return true end end
  return false
end
M.isPassable = isPass

-- Turn a Geo Scanner result into map columns. ox,oy,oz is the scanner block.
-- The topmost solid block of each column is its surface. Trees and walls simply
-- come out as tall columns, which the planner rejects through its step limit.
function M.fromScan(map, blocks, ox, oy, oz, radius)
  local top = {}
  for _, b in ipairs(blocks) do
    local dx, dy, dz = util.round(b.x), util.round(b.y), util.round(b.z)
    if not isPass(b.name) and not (dx == 0 and dy == 0 and dz == 0) then
      local k = dx * 1000 + dz
      if not top[k] or dy > top[k].y then top[k] = { y = dy, wet = M.isLiquid(b.name) } end
    end
  end
  for dx = -radius, radius do
    for dz = -radius, radius do
      local c = top[dx * 1000 + dz]
      if not c then map.put(ox + dx, oz + dz, M.DROP, oy - radius)
      else map.put(ox + dx, oz + dz, c.wet and M.WATER or M.GROUND, oy + c.y) end
    end
  end
  local c = top[0]
  return c and oy + c.y or nil                 -- surface height below the scanner
end

return M
