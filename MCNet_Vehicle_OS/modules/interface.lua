-- Small drawing kit: buffered window, buttons, bars, map view.
local terrain = require("terrain_mapping")
local util = require("util")
local M = {}

M.palette = {
  [colors.black] = 0x11150f, [colors.gray] = 0x2b332a, [colors.lightGray] = 0x9ba696, [colors.white] = 0xe8ede2,
  [colors.lime] = 0x86c84a, [colors.yellow] = 0xe8b23a, [colors.orange] = 0xe0862e, [colors.red] = 0xc8402e,
  -- terrain
  [colors.green] = 0x41964d, [colors.cyan] = 0x20563e, [colors.brown] = 0xa87943, [colors.blue] = 0x236bc1,
  [colors.purple] = 0x683b84, [colors.pink] = 0x6b6f78, [colors.lightBlue] = 0x7fc4e8, [colors.magenta] = 0xd8d0a0,
}

local key = {
  { colors.blue, "Water" }, { colors.cyan, "Low" }, { colors.green, "Level" },
  { colors.brown, "Hill" }, { colors.magenta, "High" },
  { colors.pink, "Wall" }, { colors.purple, "Drop" },
}

local function surface(class, height, base)
  if class == terrain.WATER then return colors.blue end
  if class == terrain.OBSTACLE then return colors.pink end
  if class == terrain.DROP then return colors.purple end
  if class ~= terrain.GROUND then return colors.black end
  local delta = height - base
  if delta < -2 then return colors.cyan end
  if delta <= 2 then return colors.green end
  if delta <= 10 then return colors.brown end
  return colors.magenta
end

function M.new(target, name)
  local self = { name = name, buttons = {}, page = 1 }
  local function setup()
    self.w, self.h = target.getSize()
    for c, v in pairs(M.palette) do target.setPaletteColor(c, v) end
    self.win = window.create(target, 1, 1, self.w, self.h, false)
  end
  self.resize = setup
  setup()

  function self.begin()
    self.buttons = {}
    self.win.setVisible(false)
    self.win.setCursorBlink(false)
    self.win.setBackgroundColor(colors.black)
    self.win.clear()
  end
  function self.finish() self.win.setVisible(true) end

  function self.text(x, y, s, fg, bg, width)
    if y < 1 or y > self.h then return end
    s = tostring(s)
    width = width or self.w - x + 1
    if #s > width then s = s:sub(1, math.max(0, width)) end
    self.win.setCursorPos(x, y)
    self.win.setTextColor(fg or colors.lightGray)
    self.win.setBackgroundColor(bg or colors.black)
    self.win.write(s)
  end
  function self.fill(x, y, w, h, bg)
    self.win.setBackgroundColor(bg)
    for i = y, y + h - 1 do self.win.setCursorPos(x, i) self.win.write((" "):rep(w)) end
  end

  -- style: nil normal, "on" active, "warn" amber, "stop" red, "off" disabled
  function self.button(x, y, label, fn, style, width)
    local w = width or #label + 2
    if x + w - 1 > self.w or y > self.h then return x end
    local fg, bg = colors.white, colors.gray
    if style == "on" then fg, bg = colors.black, colors.lime
    elseif style == "warn" then fg, bg = colors.black, colors.yellow
    elseif style == "stop" then fg, bg = colors.white, colors.red
    elseif style == "off" then fg, bg, fn = colors.gray, colors.black, nil end
    local pad = math.max(0, w - #label)
    local l = math.floor(pad / 2)
    self.text(x, y, ((" "):rep(l) .. label .. (" "):rep(pad - l)):sub(1, w), fg, bg)
    if fn then self.buttons[#self.buttons + 1] = { x = x, y = y, w = w, h = 1, fn = fn } end
    return x + w + 1
  end
  function self.zone(x, y, w, h, fn) self.buttons[#self.buttons + 1] = { x = x, y = y, w = w, h = h, fn = fn } end

  function self.bar(x, y, w, frac, color)
    local n = util.clamp(util.round(w * frac), 0, w)
    self.fill(x, y, w, 1, colors.gray)
    if n > 0 then self.fill(x, y, n, 1, color) end
  end

  -- Later buttons sit on top.
  function self.click(x, y)
    for i = #self.buttons, 1, -1 do
      local b = self.buttons[i]
      if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then b.fn(x - b.x + 1, y - b.y + 1) return true end
    end
    return false
  end

  function self.mapKey(y, base)
    local x = 1
    for _, item in ipairs(key) do
      local label = self.w >= 42 and item[2] or item[2]:sub(1, 2)
      self.text(x, y, " ", nil, item[1])
      self.text(x + 1, y, label, colors.white)
      x = x + #label + 2
    end
    local level = "Y=" .. base
    if x + #level - 1 <= self.w then self.text(x, y, level, colors.lightGray) end
  end

  -- marks: { {x, z, ch, fg}, ... } in world coordinates, later ones on top.
  function self.map(x, y, w, h, map, cx, cz, scale, refY, marks)
    local grid, above = {}, {}
    -- A character cell is about 1.5 times as tall as it is wide.
    local sz = scale * 1.5
    for row = 1, h do
      local ch, fg, bg, left = {}, {}, {}, nil
      for col = 1, w do
        local wx, wz = cx + (col - w / 2 - 0.5) * scale, cz + (row - h / 2 - 0.5) * sz
        local class, gy = map.get(wx, wz)
        local c = surface(class, gy, refY)
        -- Compare adjacent samples only. Gaps and water break contour lines.
        local band = class == terrain.GROUND and math.floor(gy / 4) or nil
        local north = above[col]
        local symbol = " "
        if band and scale <= 2 then
          if north and north ~= band then symbol = "-" end
          if left and left ~= band then symbol = symbol == "-" and "+" or "|" end
        end
        above[col], left = band, band
        ch[col], fg[col], bg[col] = symbol, colors.toBlit(colors.gray), colors.toBlit(c)
      end
      grid[row] = { ch, fg, bg }
    end
    for _, m in ipairs(marks) do
      local col = util.round((m.x - cx) / scale + w / 2 + 0.5)
      local row = util.round((m.z - cz) / sz + h / 2 + 0.5)
      local s = m.ch
      if row >= 1 and row <= h then
        for i = 1, #s do
          local k = col + i - 1
          if k >= 1 and k <= w then
            grid[row][1][k], grid[row][2][k] = s:sub(i, i), colors.toBlit(m.fg)
            grid[row][3][k] = colors.toBlit(colors.black)
          end
        end
      end
    end
    for row = 1, h do
      self.win.setCursorPos(x, y + row - 1)
      self.win.blit(table.concat(grid[row][1]), table.concat(grid[row][2]), table.concat(grid[row][3]))
    end
  end
  function self.unproject(col, row, w, h, cx, cz, scale)
    return math.floor(cx + (col - w / 2 - 0.5) * scale), math.floor(cz + (row - h / 2 - 0.5) * scale * 1.5)
  end
  return self
end

M.arrows = { "^", "/", ">", "\\", "v", "/", "<", "\\" }
function M.arrow(heading) return M.arrows[math.floor((heading or 0) / 45 + 0.5) % 8 + 1] end

return M
