-- Vehicle settings, defaults and validation.
local util = require("util")
local store = require("persistence")
local M = {}

M.VERSION = "1.1.0"

M.defaults = {
  name = "VNGR-LC1", profile = "warzone-tank",
  forward = "-x",                    -- which way the front faces inside the vehicle
  hw = {}, gears = {}, invertSteer = {}, trim = {}, brakeBias = {},
  steerRate = 5, topSpeed = 6,       -- full steer range per second, blocks per second
  positionSource = "auto",           -- auto, lodestone or gps
  navOffset = { f = 0, u = 0, r = 0 }, modemOffset = { f = 0, u = 0, r = 0 },
  tableHeight = 2.5,                 -- Navigation Table centre above the ground
  sensors = {}, autoReload = true, manualLimit = 1, manualTimeout = 750,
  nav = {
    cruise = 4, unknownSpeed = 2.5, crawl = 1.2, decel = 2.5, clearance = 6.5, maxStep = 1, maxDrop = 1.6, maxTilt = 28,
    arrive = 3, standoff = 3, offRoute = 7, backup = 9, pivot = true, maxRetries = 4, stuckMs = 5000, noProgressMs = 180000,
    allowUnknown = true, horizon = 72, maxNodes = 6000, playerGap = 9,
  },
  fuel = {
    engineLow = 2500, engineFill = 3900, reserve = 20, capacity = 0, autoReturn = true,
    fluids = { ["petrochem:diesel"] = true, ["petrochem:fuel_oil"] = true, ["petrochem:petroleum"] = true },
  },
  aimIgnore = { startraveler24 = true, cytxunlimited = true }, -- lowercase player names mapped to true
  linkTimeout = 5000,
}

function M.load() return util.defaults(store.load("config.dat", {}), M.defaults) end
function M.save(cfg) return store.save("config.dat", cfg) end

-- Settings HQ may change remotely: path -> { min, max } or "boolean".
M.remote = {
  ["nav.cruise"] = { 1, 12 }, ["nav.clearance"] = { 3, 10 }, ["nav.standoff"] = { 1, 8 }, ["nav.maxStep"] = { 0, 2 },
  ["nav.playerGap"] = { 4, 20 }, ["nav.allowUnknown"] = "boolean", ["nav.pivot"] = "boolean", ["fuel.reserve"] = { 5, 60 },
  ["fuel.autoReturn"] = "boolean", ["autoReload"] = "boolean", ["manualLimit"] = { 0.2, 1 },
}
function M.get(cfg, path)
  for k in path:gmatch("[^.]+") do cfg = type(cfg) == "table" and cfg[k] or nil end
  return cfg
end
function M.set(cfg, path, v)
  local rule = M.remote[path]
  if not rule then return false, "not a remote setting" end
  if rule == "boolean" then
    if type(v) ~= "boolean" then return false, "expected true or false" end
  elseif type(v) ~= "number" or not (v >= rule[1] and v <= rule[2]) then
    return false, ("must be between %s and %s"):format(rule[1], rule[2])
  end
  local t, last = cfg, nil
  for k in path:gmatch("[^.]+") do if last then t = t[last] end last = k end
  t[last] = v
  return true
end

return M
