-- Pairing codes, encryption and message authentication (SHA-256 based).
--
-- Ender modem traffic can be read by anyone who opens the channel, so messages
-- are encrypted as well as signed: otherwise an enemy could track the vehicle.
-- The pairing code is typed by hand and never sent over the air.
local M = {}
local band, bxor, bnot, rrot, rsh = bit32.band, bit32.bxor, bit32.bnot, bit32.rrotate, bit32.rshift
local char, byte = string.char, string.byte

local K = {}
do
  local n, i = 2, 0
  local function prime(p)
    for d = 2, math.floor(math.sqrt(p)) do if p % d == 0 then return false end end
    return true
  end
  while i < 64 do
    if prime(n) then
      i = i + 1
      local c = n ^ (1 / 3)
      -- Refine the cube root so 32 fractional bits are exact.
      for _ = 1, 3 do c = c - (c * c * c - n) / (3 * c * c) end
      K[i] = math.floor((c % 1) * 2 ^ 32)
    end
    n = n + 1
  end
end

function M.sha256(msg)
  local h1, h2, h3, h4, h5, h6, h7, h8 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
  local len = #msg
  local bits = len * 8
  msg = msg .. "\128" .. ("\0"):rep((55 - len) % 64) .. "\0\0\0" ..
    char(math.floor(bits / 2 ^ 32) % 256, math.floor(bits / 2 ^ 24) % 256, math.floor(bits / 2 ^ 16) % 256,
      math.floor(bits / 256) % 256, bits % 256)
  local w = {}
  for o = 1, #msg, 64 do
    for i = 1, 16 do
      local a, b, c, d = byte(msg, o + i * 4 - 4, o + i * 4 - 1)
      w[i] = a * 16777216 + b * 65536 + c * 256 + d
    end
    for i = 17, 64 do
      local x, y = w[i - 15], w[i - 2]
      w[i] = (w[i - 16] + bxor(rrot(x, 7), rrot(x, 18), rsh(x, 3)) + w[i - 7]
        + bxor(rrot(y, 17), rrot(y, 19), rsh(y, 10))) % 4294967296
    end
    local a, b, c, d, e, f, g, h = h1, h2, h3, h4, h5, h6, h7, h8
    for i = 1, 64 do
      local t1 = h + bxor(rrot(e, 6), rrot(e, 11), rrot(e, 25)) + bxor(band(e, f), band(bnot(e), g)) + K[i] + w[i]
      local t2 = bxor(rrot(a, 2), rrot(a, 13), rrot(a, 22)) + bxor(band(a, b), band(a, c), band(b, c))
      h, g, f, e, d, c, b, a = g, f, e, (d + t1) % 4294967296, c, b, a, (t1 + t2) % 4294967296
    end
    h1, h2, h3, h4 = (h1 + a) % 4294967296, (h2 + b) % 4294967296, (h3 + c) % 4294967296, (h4 + d) % 4294967296
    h5, h6, h7, h8 = (h5 + e) % 4294967296, (h6 + f) % 4294967296, (h7 + g) % 4294967296, (h8 + h) % 4294967296
  end
  local out = {}
  for i, v in ipairs { h1, h2, h3, h4, h5, h6, h7, h8 } do
    out[i] = char(math.floor(v / 16777216), math.floor(v / 65536) % 256, math.floor(v / 256) % 256, v % 256)
  end
  return table.concat(out)
end

local function xorPad(key, n)
  local t = {}
  for i = 1, 64 do t[i] = char(bxor(byte(key, i) or 0, n)) end
  return table.concat(t)
end

function M.hmac(key, msg)
  if #key > 64 then key = M.sha256(key) end
  return M.sha256(xorPad(key, 0x5c) .. M.sha256(xorPad(key, 0x36) .. msg))
end

function M.hex(s) return (s:gsub(".", function(c) return ("%02x"):format(byte(c)) end)) end

-- Pairing codes: 19 random characters (95 bits) and one check character.
local ALPHA = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
local pool = ""
function M.stir(...) pool = M.sha256(pool .. table.concat({ ... }, "|") .. os.epoch("utc") .. os.clock() .. math.random()) end

local function checkChar(body)
  local v = byte(M.sha256("mcnet-check" .. body)) % 32
  return ALPHA:sub(v + 1, v + 1)
end

function M.newCode()
  M.stir(os.getComputerID(), tostring({}))
  local out = {}
  for i = 1, 19 do
    M.stir(i)
    local v = byte(pool) % 32
    out[i] = ALPHA:sub(v + 1, v + 1)
  end
  local body = table.concat(out)
  local code = body .. checkChar(body)
  return (code:gsub("(....)", "%1-"):gsub("%-$", ""))
end

function M.cleanCode(text)
  local s = text:upper():gsub("[^A-Z0-9]", "")
  if #s ~= 20 then return nil, "The code has 20 characters; you typed " .. #s end
  if checkChar(s:sub(1, 19)) ~= s:sub(20) then return nil, "That code has a typo. Check it and try again" end
  return s
end

function M.keys(code)
  local s = assert(M.cleanCode(code))
  local c = M.sha256("mcnet-channel" .. s)
  return {
    enc = M.sha256("mcnet-encrypt" .. s),
    mac = M.sha256("mcnet-sign" .. s),
    channel = 10000 + (byte(c, 1) * 256 + byte(c, 2)) % 50000,
  }
end

local function crypt(key, nonce, data)
  local out = {}
  for i = 0, math.ceil(#data / 32) - 1 do
    local ks = M.sha256(key .. nonce .. ":" .. i)
    local a = { byte(data, i * 32 + 1, i * 32 + 32) }
    local k = { byte(ks, 1, #a) }
    for j = 1, #a do a[j] = bxor(a[j], k[j]) end
    out[#out + 1] = char(table.unpack(a))
  end
  return table.concat(out)
end

-- dir marks the sender's side so a message cannot be reflected to its sender.
function M.seal(keys, dir, t, n, plain)
  local nonce = dir .. ":" .. ("%.0f"):format(t) .. ":" .. n
  local c = crypt(keys.enc, nonce, plain)
  return { p = "mcnet1", d = dir, t = t, n = n, c = c, m = M.hmac(keys.mac, nonce .. "|" .. c):sub(1, 16) }
end

function M.open(keys, dir, msg)
  if type(msg) ~= "table" or msg.p ~= "mcnet1" or type(msg.c) ~= "string" or type(msg.m) ~= "string"
    or type(msg.t) ~= "number" or type(msg.n) ~= "number" or #msg.c > 20000 then return nil, "malformed" end
  if msg.d ~= dir then return nil, "wrong direction" end
  local nonce = dir .. ":" .. ("%.0f"):format(msg.t) .. ":" .. msg.n
  if M.hmac(keys.mac, nonce .. "|" .. msg.c):sub(1, 16) ~= msg.m then return nil, "bad signature" end
  return crypt(keys.enc, nonce, msg.c)
end

return M
