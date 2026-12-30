-- Crash-safe config files and size-bounded logs.
local M = {}
M.root = "/mcnet/data"

local function path(name) return fs.combine(M.root, name) end

function M.save(name, value)
  local p, tmp, bak = path(name), path(name .. ".tmp"), path(name .. ".bak")
  fs.makeDir(fs.getDir(p))
  local text = textutils.serialise(value, { compact = true })
  local f = fs.open(tmp, "w")
  if not f then return false, "cannot write " .. tmp end
  local ok, err = pcall(function() f.write(text) f.close() end)
  if not ok then pcall(f.close) fs.delete(tmp) return false, tostring(err) end
  if fs.exists(p) then fs.delete(bak) fs.move(p, bak) end
  fs.move(tmp, p)
  return true
end

local function read(p)
  if not fs.exists(p) then return nil end
  local f = fs.open(p, "r")
  if not f then return nil end
  local text = f.readAll()
  f.close()
  return textutils.unserialise(text)
end

function M.load(name, default)
  local v = read(path(name))
  if v == nil then v = read(path(name .. ".bak")) end
  if v == nil then return default end
  return v
end

function M.delete(name)
  fs.delete(path(name)) fs.delete(path(name .. ".bak"))
end

-- Binary blobs (terrain tiles).
function M.saveRaw(name, data)
  local p = path(name)
  fs.makeDir(fs.getDir(p))
  local f = fs.open(p, "wb")
  if not f then return false end
  f.write(data) f.close()
  return true
end

function M.loadRaw(name)
  local p = path(name)
  if not fs.exists(p) then return nil end
  local f = fs.open(p, "rb")
  local d = f.readAll()
  f.close()
  return d
end

function M.list(dir)
  local p = path(dir)
  return fs.isDir(p) and fs.list(p) or {}
end

M.maxLog = 16000
function M.log(line, name)
  local p = path(name or "events.log")
  fs.makeDir(fs.getDir(p))
  if fs.exists(p) and fs.getSize(p) > M.maxLog then
    fs.delete(p .. ".old") fs.move(p, p .. ".old")
  end
  local f = fs.open(p, "a")
  if f then
    f.writeLine(os.date("!%m-%d %H:%M:%S ") .. line)
    f.close()
  end
end

return M
