-- Peripheral discovery. Matches on methods first, so renamed or replaced
-- blocks are still recognised.
local util = require("util")
local M = {}

-- role -> methods that must all be present
M.roles = {
  wheel     = { "setSteering", "setBrake", "getSpeed" },
  relay     = { "setOutput", "getOutput" },
  nav       = { "getOrientation", "getDistanceToTarget", "getRelativeAngle" },
  assembler = { "isAssembled", "getMass" },
  optical   = { "hasHit", "getDistance", "getBlock" },
  velocity  = { "getVelocity", "getAxis" },
  cannon    = { "setTargetAngles", "fire", "getInfo" },
  scanner   = { "scanBlocks" },
  detector  = { "getOnlinePlayers", "getPlayer" },
  tank      = { "tanks", "pushFluid" },
  inventory = { "list", "size", "pushItems" },
  environment = { "getDimension" },
}

function M.discover()
  local found, all = {}, {}
  for role in pairs(M.roles) do found[role] = {} end
  found.modem = {}
  for _, name in ipairs(peripheral.getNames()) do
    local methods = peripheral.getMethods(name) or {}
    local has = util.set(methods)
    all[#all + 1] = { name = name, types = { peripheral.getType(name) }, methods = methods }
    for role, need in pairs(M.roles) do
      local ok = true
      for _, m in ipairs(need) do if not has[m] then ok = false break end end
      if ok then table.insert(found[role], name) end
    end
    if has.isWireless and util.call(name, "isWireless") then table.insert(found.modem, name) end
  end
  for _, l in pairs(found) do table.sort(l) end
  return found, all
end

-- Fill cfg.hw. A configured name that is still attached always wins.
function M.assign(cfg, found)
  local hw = cfg.hw
  local function one(key, list, pick)
    if hw[key] and peripheral.isPresent(hw[key]) then return end
    hw[key] = pick and pick(list) or list[1]
  end
  one("modem", found.modem)
  one("nav", found.nav)
  one("assembler", found.assembler)
  one("cannon", found.cannon)
  one("detector", found.detector)
  one("scanner", found.scanner)
  one("environment", found.environment)
  local function engine(l)
    for _, n in ipairs(l) do if n:find("engine") then return n end end
  end
  one("engine", found.tank, engine)
  local tanks = {}
  for _, n in ipairs(found.tank) do if not n:find("engine") then tanks[#tanks + 1] = n end end
  hw.tanks = tanks
  hw.wheels = found.wheel
  hw.relays = found.relay
  M.assignAmmo(hw, found)
  return hw
end

-- Rebuild only inventory routes on cable changes. Never use a mount as a source.
function M.assignAmmo(hw, found)
  local mounts = util.set(found.cannon)
  local boxes, storage = {}, {}
  local direct, compact, hopper
  for _, n in ipairs(found.inventory) do
    local block = n:match("([^:]+)$")
    if n == hw.cannon then direct = n
    elseif block:find("compact_cannon_mount") then compact = compact or n
    elseif not mounts[n] and not block:find("cannon_mount") then
      if block:find("hopper") then hopper = hopper or n
      elseif block:find("ammo") or block:find("ammunition") then boxes[#boxes + 1] = n
      elseif not block:find("cannon") and not block:find("wheel") and not block:find("navigation") then
        storage[#storage + 1] = n
      end
    end
  end
  hw.ammoBoxes = #boxes
  for _, n in ipairs(storage) do boxes[#boxes + 1] = n end
  hw.chests = boxes
  hw.feeder = not direct and hopper or nil
  hw.cannonInput = direct or (not hopper and compact or nil)
  hw.compactCannon = nil -- discard old saved route
end

-- getSelfId() is the block's packed position (16 hex digits), which gives the
-- wheel layout without asking the player anything.
function M.decodeId(id)
  if type(id) ~= "string" or #id ~= 16 then return nil end
  local hi, lo = tonumber(id:sub(1, 8), 16), tonumber(id:sub(9), 16)
  if not hi or not lo then return nil end
  local x = math.floor(hi / 64)
  local z = (hi % 64) * 1048576 + math.floor(lo / 4096)
  local y = lo % 4096
  if x >= 33554432 then x = x - 67108864 end
  if z >= 33554432 then z = z - 67108864 end
  if y >= 2048 then y = y - 4096 end
  return x, y, z
end

M.axes = {
  ["-x"] = { x = -1, z = 0 }, ["+x"] = { x = 1, z = 0 },
  ["-z"] = { x = 0, z = -1 }, ["+z"] = { x = 0, z = 1 },
}

-- Offset of a wheel from the wheelbase centre, in forward/right blocks.
-- Returns ordered list of { name, f, r, label } and the wheelbase figures.
function M.layout(names, forward)
  local w, n = {}, 0
  local cx, cz = 0, 0
  for _, name in ipairs(names) do
    local x, y, z = M.decodeId(util.call(name, "getSelfId"))
    if x then
      n = n + 1
      w[n] = { name = name, x = x, y = y, z = z }
      cx, cz = cx + x, cz + z
    end
  end
  if n == 0 then return {}, "wheel positions unavailable" end
  cx, cz = cx / n, cz / n
  local f = M.axes[forward]
  local rows = {}
  for _, e in ipairs(w) do
    e.f = (e.x - cx) * f.x + (e.z - cz) * f.z
    e.r = (e.x - cx) * -f.z + (e.z - cz) * f.x      -- right-hand side of forward
    rows[e.f] = true
  end
  local order = {}
  for k in pairs(rows) do order[#order + 1] = k end
  table.sort(order, function(a, b) return a > b end)
  for _, e in ipairs(w) do
    local row
    for i, k in ipairs(order) do if k == e.f then row = i end end
    local rn = row == 1 and "front" or (row == #order and "rear" or (#order == 3 and "middle" or "row " .. row))
    e.row = row
    e.label = rn .. " " .. (e.r < 0 and "left" or "right")
  end
  table.sort(w, function(a, b) if a.row ~= b.row then return a.row < b.row end return a.r < b.r end)
  return w
end

-- Best guess at which way is forward: the wheel spread gives the long axis and
-- the cannon mount sits nearer one end. Returns axis, and whether it is a guess.
function M.guessForward(names, cannon)
  local xs, zs = {}, {}
  for _, name in ipairs(names) do
    local x, _, z = M.decodeId(util.call(name, "getSelfId"))
    if x then xs[#xs + 1] = x zs[#zs + 1] = z end
  end
  if #xs < 2 then return "-x", true end
  local function span(t) return math.max(table.unpack(t)) - math.min(table.unpack(t)) end
  local ax, t = "x", xs
  if span(zs) > span(xs) then ax, t = "z", zs end
  local mid = (math.max(table.unpack(t)) + math.min(table.unpack(t))) / 2
  local info = cannon and util.call(cannon, "getInfo")
  if type(info) == "table" and info[ax] and info[ax] ~= mid then
    return (info[ax] < mid and "-" or "+") .. ax, false
  end
  return "-" .. ax, true
end

return M
