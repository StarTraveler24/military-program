-- Encrypted link between one vehicle and headquarters.
-- Handles replay rejection, command retries, acknowledgements and duplicates.
local auth = require("authentication")
local util = require("util")
local M = {}

M.FRESH_MS = 5000     -- both computers share the server clock
M.RETRY_MS = 1200
M.TRIES = 4

-- role: "V" (vehicle or scout) or "H" (headquarters)
function M.newLink(code, role, transmit)
  local self = {
    keys = auth.keys(code), role = role, peer = role == "V" and "H" or "V",
    seq = 0, lastT = util.now(), lastN = 0, lastHeard = 0,
    pending = {}, done = {}, doneOrder = {}, nextId = 1,
    rejected = 0, sent = 0, received = 0,
  }
  self.channel = self.keys.channel

  function self.send(kind, body)
    self.seq = self.seq + 1
    self.sent = self.sent + 1
    local plain = textutils.serialise({ k = kind, b = body }, { compact = true, allow_repetitions = true })
    transmit(self.channel, self.channel, auth.seal(self.keys, role, util.now(), self.seq, plain))
  end

  -- Returns kind, body for a valid new message, or nil, reason.
  function self.receive(msg)
    if type(msg) ~= "table" or msg.d == role then return nil, "own side" end
    local now = util.now()
    if type(msg.t) == "number" and type(msg.n) == "number" then
      if math.abs(now - msg.t) > M.FRESH_MS then self.rejected = self.rejected + 1 return nil, "stale" end
      if msg.t < self.lastT or (msg.t == self.lastT and msg.n <= self.lastN) then
        self.rejected = self.rejected + 1
        return nil, "replayed"
      end
    end
    local plain, err = auth.open(self.keys, self.peer, msg)
    if not plain then self.rejected = self.rejected + 1 return nil, err end
    local data = textutils.unserialise(plain)
    if type(data) ~= "table" or type(data.k) ~= "string" then return nil, "malformed" end
    self.lastT, self.lastN, self.lastHeard = msg.t, msg.n, now
    self.received = self.received + 1

    if data.k == "ack" then
      local b = type(data.b) == "table" and data.b or {}
      local p = self.pending[b.id]
      if p then
        self.pending[b.id] = nil
        if p.cb then p.cb(b.ok, b.info) end
      end
      return "ack", b
    elseif data.k == "cmd" then
      local b = data.b
      if type(b) ~= "table" or type(b.id) ~= "string" then return nil, "malformed" end
      if self.done[b.id] then            -- a retry of something already carried out
        self.send("ack", self.done[b.id])
        return nil, "duplicate"
      end
    end
    return data.k, data.b
  end

  -- Send a command that must arrive. cb(ok, info) runs once.
  function self.request(cmd, args, cb)
    local id = ("%.0f-%d"):format(util.now(), self.nextId)
    self.nextId = self.nextId + 1
    local body = { id = id, c = cmd, a = args }
    self.pending[id] = { body = body, cb = cb, tries = 1, at = util.now() }
    self.send("cmd", body)
    return id
  end

  function self.acknowledge(id, ok, info)
    local ack = { id = id, ok = ok and true or false, info = info }
    self.done[id] = ack
    self.doneOrder[#self.doneOrder + 1] = id
    if #self.doneOrder > 60 then self.done[table.remove(self.doneOrder, 1)] = nil end
    self.send("ack", ack)
  end

  -- Call a few times per second to resend unanswered commands.
  function self.tick()
    local now = util.now()
    local failed = {}
    for id, p in pairs(self.pending) do
      if now - p.at > M.RETRY_MS then
        if p.tries >= M.TRIES then failed[#failed + 1] = id
        else p.tries, p.at = p.tries + 1, now self.send("cmd", p.body) end
      end
    end
    for _, id in ipairs(failed) do
      local p = self.pending[id]
      self.pending[id] = nil
      if p.cb then p.cb(false, "no reply") end
    end
  end

  function self.age() return util.now() - self.lastHeard end
  return self
end

function M.findModem(preferred)
  if preferred and peripheral.isPresent(preferred) and util.call(preferred, "isWireless") then return preferred end
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.hasType(n, "modem") and util.call(n, "isWireless") then return n end
  end
end

return M
