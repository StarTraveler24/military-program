-- The maths behind automatic calibration. No peripherals here.
--
-- While a vehicle turns on the spot, its GPS modem runs on a circle around the
-- centre of the wheels. The circle gives the modem's place on the vehicle, and
-- comparing it with the Navigation Table gives the table and the lodestone.
local M = {}

-- Least squares for rows { a1..an, value }. Returns solution and rms error.
function M.fit(rows, n)
  local A = {}
  for i = 1, n do
    A[i] = {}
    for j = 1, n + 1 do
      local s = 0
      for _, r in ipairs(rows) do s = s + r[i] * r[j] end
      A[i][j] = s
    end
  end
  for i = 1, n do
    local p = i
    for k = i + 1, n do if math.abs(A[k][i]) > math.abs(A[p][i]) then p = k end end
    if math.abs(A[p][i]) < 1e-3 then return nil end
    A[i], A[p] = A[p], A[i]
    for k = 1, n do
      if k ~= i then
        local m = A[k][i] / A[i][i]
        for j = i, n + 1 do A[k][j] = A[k][j] - m * A[i][j] end
      end
    end
  end
  local x, sq = {}, 0
  for i = 1, n do x[i] = A[i][n + 1] / A[i][i] end
  for _, r in ipairs(rows) do
    local v = -r[n + 1]
    for i = 1, n do v = v + r[i] * x[i] end
    sq = sq + v * v
  end
  return x, math.sqrt(sq / #rows)
end

-- samples: { f = fwd, r = right, u = up (world vectors), m = { x, y, z }, w = { x, y, z } or nil }
-- m: GPS position of the modem. w: table position if the lodestone were at 0,0,0.
-- value(s) = fixed point + fwd * f + right * r, in the horizontal plane.
local function circle(list, value)
  local rows = {}
  for _, s in ipairs(list) do
    local p = value(s)
    rows[#rows + 1] = { 1, 0, s.f[1], s.r[1], p[1] }
    rows[#rows + 1] = { 0, 1, s.f[3], s.r[3], p[3] }
  end
  local x, rms = M.fit(rows, 4)
  if not x then return nil end
  return { x = x[1], z = x[2], f = x[3], r = x[4], rms = rms }
end

-- Modem offset from the wheel centre. Turning right and left are fitted apart
-- and averaged, so sideways slip and the radius of a wide turn cancel out.
function M.modem(right, left)
  local value = function(s) return s.m end
  local a, b = circle(right, value), circle(left, value)
  if not a or not b then return nil, "not enough turning" end
  return { f = (a.f + b.f) / 2, r = (a.r + b.r) / 2, rms = math.max(a.rms, b.rms), skew = math.abs(a.f - b.f) / 2 }
end

-- Lodestone centre, and modem offset from the table. y holds lodestone height
-- plus modem height above the table: level ground cannot separate those two.
function M.lodestone(list)
  local up = 0
  local c
  for _ = 1, 2 do
    c = circle(list, function(s) return { s.m[1] - s.w[1] - s.u[1] * up, 0, s.m[3] - s.w[3] - s.u[3] * up } end)
    if not c then return nil, "not enough turning" end
    local y = 0
    for _, s in ipairs(list) do y = y + s.m[2] - s.w[2] - s.f[2] * c.f - s.r[2] * c.r end
    c.y = y / #list
  end
  return c
end

-- Blocks of a vehicle sit on a grid. Move a measured offset (forward, right) to
-- the nearest block centre. wheels: layout rows with plot x, z and f, r.
-- Returns f, r and how far it was moved.
function M.snap(f, r, wheels)
  local w = wheels[1]
  local sf = w.f + math.floor(f - w.f + 0.5)
  local sr = w.r + math.floor(r - w.r + 0.5)
  return sf, sr, math.max(math.abs(sf - f), math.abs(sr - r))
end

return M
