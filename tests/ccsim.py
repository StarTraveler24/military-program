"""A small ComputerCraft simulator that runs CC:Tweaked's real BIOS and ROM.

Needs `pip install lupa` and an unpacked copy of the mod's `data/computercraft/lua`
folder; point the CC_ROM environment variable at it (see tests/README.md).
Virtual time: nothing sleeps, so minutes of play run in seconds.
"""
import heapq, itertools, math, os, pathlib, random, struct, zlib
import lupa.lua52 as lupa

ROM = pathlib.Path(os.environ.get("CC_ROM", "rom"))
TICK = 50
EPOCH = 1_790_000_000_000

HOST = r'''
local host, isAdvanced = ...
local yield, pack, unpack = coroutine.yield, table.pack, table.unpack
-- Cobalt, like Lua 5.1, accepts "%x" for any x in a gsub replacement.
local gsub = string.gsub
string.gsub = function(s, p, r, n)
  if type(r) == "string" then r = gsub(r, "%%([^%d%%])", "%1") end
  return gsub(s, p, r, n)
end
local function conv(v) return v end
-- Main-thread methods answer one tick later, like the real mod.
local function invoke(owner, name, method, ...)
  local mode, a, b, c, d = host.call(owner, name, method, pack(...))
  if mode == "task" then
    while true do
      local e, id = yield("task_complete")
      if e == "terminate" then error("Terminated", 0) end
      if e == "task_complete" and id == a then break end
    end
    mode, a, b, c, d = host.result(a)
  end
  if mode == "error" then error(a, 0) end
  return a, b, c, d
end
local sides = { "top", "bottom", "left", "right", "front", "back" }
peripheral = {
  isPresent = function(s) return host.isDirect(s) end,
  getType = function(s) return host.types(s) end,
  hasType = function(s, t) return host.hasType(s, t) end,
  getMethods = function(s) return host.methods(s) end,
  call = function(s, m, ...)
    if host.isHub(s) then
      if m == "getNamesRemote" then return host.remotes()
      elseif m == "isPresentRemote" then return host.isRemote((...))
      elseif m == "getTypeRemote" then return host.types((...))
      elseif m == "hasTypeRemote" then return host.hasType(...)
      elseif m == "getMethodsRemote" then return host.methods((...))
      elseif m == "callRemote" then local n, mm = ... return invoke("remote", n, mm, select(3, ...))
      elseif m == "isWireless" then return false end
      error("no such method " .. m, 0)
    end
    return invoke("direct", s, m, ...)
  end,
}
redstone = { getSides = function() return sides end, setOutput = function() end, getOutput = function() return false end, getInput = function() return false end }
rs = redstone
fs = {
  list = function(p) local r = host.fslist(p) if type(r) == "string" then error(r, 2) end return r end,
  exists = host.exists, isDir = host.isdir, isReadOnly = host.readonly,
  getName = host.getname, getDir = host.getdir, getSize = host.size,
  getFreeSpace = host.free, getDrive = function() return "hdd" end, getCapacity = function() return 1000000 end,
  makeDir = host.mkdir, delete = host.delete,
  move = function(a, b) local e = host.move(a, b) if e then error(e, 2) end end,
  copy = function(a, b) local e = host.copy(a, b) if e then error(e, 2) end end,
  combine = function(...) local t = pack(...) for i = 1, t.n do if type(t[i]) ~= "string" then error("bad argument #" .. i, 2) end end return host.combine(t) end,
  attributes = function(p) return { size = host.size(p), isDir = host.isdir(p), isReadOnly = false, created = 0, modified = 0 } end,
  open = function(p, m)
    local bin = m:find("b") ~= nil
    m = m:gsub("b", "")
    if m == "r" then
      local d = host.read(p)
      if not d then return nil, "/" .. p .. ": No such file" end
      local pos, open = 1, true
      return {
        readAll = function() if not open then error("attempt to use a closed file", 2) end local r = d:sub(pos) pos = #d + 1 return r end,
        readLine = function(nl) if pos > #d then return nil end local e = d:find("\n", pos, true) or #d + 1 local r = d:sub(pos, e - (nl and 0 or 1)) pos = e + 1 return r end,
        read = function(n) if pos > #d then return nil end if n then local r = d:sub(pos, pos + n - 1) pos = pos + n return r end pos = pos + 1 return bin and d:byte(pos - 1) or d:sub(pos - 1, pos - 1) end,
        close = function() open = false end,
        seek = function() return pos - 1 end,
      }
    end
    if not host.canwrite(p) then return nil, "/" .. p .. ": Access denied" end
    local buf, open = { m == "a" and host.read(p) or "" }, true
    host.write(p, table.concat(buf))
    local function flush() if not host.write(p, table.concat(buf)) then error("Out of space", 3) end end
    return {
      write = function(s) if not open then error("attempt to use a closed file", 2) end buf[#buf + 1] = type(s) == "number" and bin and string.char(s) or tostring(s) end,
      writeLine = function(s) buf[#buf + 1] = tostring(s) .. "\n" end,
      flush = flush, close = function() flush() open = false end,
    }
  end,
}
fs.find = nil
os = {
  getComputerID = host.id, computerID = host.id,
  getComputerLabel = host.label, computerLabel = host.label, setComputerLabel = host.setlabel,
  clock = host.clock, epoch = host.epoch, time = function() return 12 end, day = function() return 1 end,
  startTimer = function(t) if type(t) ~= "number" then error("bad argument #1 (number expected)", 2) end return host.timer(t) end,
  cancelTimer = host.cancel, setAlarm = function() return 0 end, cancelAlarm = function() end,
  queueEvent = function(n, ...) host.queue(pack(n, ...)) end,
  shutdown = function() host.power("off") end, reboot = function() host.power("reboot") end,
  date = function(f, t) return host.date(f, t) end,
}
if host.http() then
  http = { nativeRequest = nil, request = function(url)
    local o = type(url) == "table" and url or { url = url }
    host.httpget(o.url) return true end, checkURL = function(url) host.queue(pack("http_check", url, true)) return true end,
    addListener = nil, websocket = function() return false end }
end
-- Terminal
local W, H = host.size2()
local function newTerm(W, H, store)
  local x, y, fg, bg, blink = 1, 1, "0", "f", false
  local ch, fc, bc, pal = {}, {}, {}, {}
  local hex = "0123456789abcdef"
  local native = { 0xf0f0f0, 0xf2b233, 0xe57fd8, 0x99b2f2, 0xdede6c, 0x7fcc19, 0xf2b2cc, 0x4c4c4c, 0x999999, 0x4c99b2, 0xb266e5, 0x3366cc, 0x7f664c, 0x57a64e, 0xcc4c4c, 0x111111 }
  for i = 1, 16 do pal[i] = native[i] end
  local function blank() local a, b, c = {}, {}, {} for i = 1, W do a[i], b[i], c[i] = " ", fg, bg end return a, b, c end
  for i = 1, H do ch[i], fc[i], bc[i] = blank() end
  local function idx(c) local n = 0 while c > 1 do c = c / 2 n = n + 1 end return n end
  local function put(s, f, b)
    if y >= 1 and y <= H then for i = 1, #s do local k = x + i - 1 if k >= 1 and k <= W then ch[y][k], fc[y][k], bc[y][k] = s:sub(i, i), f and f:sub(i, i) or fg, b and b:sub(i, i) or bg end end end
    x = x + #s
  end
  local t = {
    write = function(s) put(tostring(s)) end,
    blit = function(s, f, b) if #s ~= #f or #s ~= #b then error("Arguments must be the same length", 2) end put(s, f, b) end,
    clear = function() for i = 1, H do ch[i], fc[i], bc[i] = blank() end end,
    clearLine = function() if ch[y] then ch[y], fc[y], bc[y] = blank() end end,
    getCursorPos = function() return x, y end, setCursorPos = function(a, b) x, y = math.floor(a), math.floor(b) end,
    getCursorBlink = function() return blink end, setCursorBlink = function(v) if type(v) ~= "boolean" then error("bad argument #1 (boolean expected)", 2) end blink = v end,
    getSize = function() return W, H end,
    scroll = function(n) for _ = 1, n do table.remove(ch, 1) table.remove(fc, 1) table.remove(bc, 1) ch[H], fc[H], bc[H] = blank() end end,
    isColour = function() return isAdvanced end, isColor = function() return isAdvanced end,
    setTextColour = function(c) fg = hex:sub(idx(c) + 1, idx(c) + 1) end, setBackgroundColour = function(c) bg = hex:sub(idx(c) + 1, idx(c) + 1) end,
    getTextColour = function() return 2 ^ (hex:find(fg) - 1) end, getBackgroundColour = function() return 2 ^ (hex:find(bg) - 1) end,
    setPaletteColour = function(c, r, g, b) if g then r = math.floor(r * 255) * 65536 + math.floor(g * 255) * 256 + math.floor(b * 255) end pal[idx(c) + 1] = r end,
    getPaletteColour = function(c) local v = pal[idx(c) + 1] return math.floor(v / 65536) / 255, math.floor(v / 256) % 256 / 255, v % 256 / 255 end,
    nativePaletteColour = function(c) local v = native[idx(c) + 1] return math.floor(v / 65536) / 255, math.floor(v / 256) % 256 / 255, v % 256 / 255 end,
    setTextScale = function() end,
  }
  for _, k in ipairs { "setTextColour", "setBackgroundColour", "getTextColour", "getBackgroundColour", "setPaletteColour", "getPaletteColour", "nativePaletteColour" } do t[k:gsub("Colour", "Color")] = t[k] end
  store(function()
    local o = {}
    for i = 1, H do o[i] = table.concat(ch[i]) .. "\1" .. table.concat(fc[i]) .. "\1" .. table.concat(bc[i]) end
    return table.concat(o, "\2"), table.concat(pal, ",")
  end)
  return t
end
term = newTerm(W, H, function(f) host.screen("term", f) end)
local monitors = {}
local rawCall = invoke
invoke = function(owner, name, method, ...)
  local mw, mh = host.monitor(name)
  if mw then
    monitors[name] = monitors[name] or newTerm(mw, mh, function(f) host.screen(name, f) end)
    local f = monitors[name][method]
    if not f then error("no method " .. method, 0) end
    return f(...)
  end
  return rawCall(owner, name, method, ...)
end
monitorMethods = nil
io, dofile, loadfile, package, require, module = nil, nil, nil, nil, nil, nil
loadstring = loadstring or load
setfenv = setfenv
_HOST = "ComputerCraft 1.120.2 (simulated)"
_CC_DEFAULT_SETTINGS = ""
if turtleApi then turtle = turtleApi(host) turtleApi = nil end
local fn = assert(load(host.bios(), "@bios.lua"))
local co = coroutine.create(fn)
local filter
return function(ev)
  if coroutine.status(co) == "dead" then return false end
  if filter and ev[1] ~= filter and ev[1] ~= "terminate" then return true end
  local ok, f = coroutine.resume(co, unpack(ev, 1, ev.n))
  if not ok then host.crash(tostring(f)) return false end
  filter = f
  return coroutine.status(co) ~= "dead"
end
'''

MONITOR_METHODS = "write blit clear clearLine getSize setCursorPos getCursorPos setCursorBlink getCursorBlink setTextScale isColor isColour setTextColor setTextColour setBackgroundColor setBackgroundColour getTextColor getTextColour getBackgroundColor getBackgroundColour setPaletteColor setPaletteColour getPaletteColor getPaletteColour scroll".split()


class Peripheral:
    """types: list of type names; methods: {name: (fn, main_thread)}"""

    def __init__(self, types, methods):
        self.types, self.methods = types if isinstance(types, list) else [types], methods


class LuaError(Exception):
    pass


def norm(p):
    out = []
    for s in str(p).replace("\\", "/").split("/"):
        s = s.strip()
        if s in ("", "."):
            continue
        if s == "..":
            if out and out[-1] != "..":
                out.pop()
            else:
                out.append("..")
        else:
            out.append(s)
    return "/".join(out)


class World:
    def __init__(self, seed=1):
        self.t = 0
        self.q, self.n = [], itertools.count()
        self.computers, self.tickers = [], []
        self.rng = random.Random(seed)
        self.modem_drop = None      # fn(sender, receiver) -> True to drop
        self.sniffed = []
        self.web = {}

    def at(self, t, fn):
        heapq.heappush(self.q, (t, next(self.n), fn))

    def run(self, seconds, until=None):
        end = self.t + int(seconds * 1000)
        while self.t < end:
            nxt = (self.t // TICK + 1) * TICK
            for f in self.tickers:
                f(TICK / 1000)
            while self.q and self.q[0][0] <= nxt:
                t, _, fn = heapq.heappop(self.q)
                self.t = max(self.t, t)
                fn()
            self.t = nxt
            if until and until():
                return True
        return until is None

    def computer(self, cid, **kw):
        c = Computer(self, cid, **kw)
        self.computers.append(c)
        return c


class Computer:
    def __init__(self, world, cid, size=(51, 19), pos=None, http=True, turtle=None):
        self.w, self.id, self.size, self.http, self.turtle = world, cid, size, http, turtle
        self.pos = pos or (lambda: (0, 64, 0))
        self.files, self.dirs = {}, {""}
        self.direct, self.remote, self.hubs = {}, {}, set()
        self.label = None
        self.crashed = None
        self.on = False
        self.open = {}
        self.screens = {}
        self.boots = 0
        self.gen = 0

    # -- wiring
    def modem(self, name, direct=False):
        ch = self.open.setdefault(name, set())

        def transmit(c, r, m):
            self.w.sniffed.append((self.id, int(c), m))
            for o in self.w.computers:
                for n, chans in o.open.items():
                    if (o is not self or n != name) and o.on and int(c) in chans:
                        if self.w.modem_drop and self.w.modem_drop(self, o):
                            continue
                        a, b = self.pos(), o.pos()
                        o.event("modem_message", n, int(c), int(r), m, math.dist(a, b), delay=TICK)
        p = Peripheral("modem", {
            "open": (lambda c: ch.add(int(c)), False), "close": (lambda c: ch.discard(int(c)), False),
            "isOpen": (lambda c: int(c) in ch, False), "isWireless": (lambda: True, False), "transmit": (transmit, False)})
        (self.direct if direct else self.remote)[name] = p

    def monitor(self, name, w, h):
        p = Peripheral("monitor", {m: (None, False) for m in MONITOR_METHODS})
        p.size = (w, h)
        self.direct[name] = p

    def find(self, name):
        return self.direct.get(name) or self.remote.get(name)

    def detach(self, name):
        (self.direct if name in self.direct else self.remote).pop(name)
        self.event("peripheral_detach", name)

    def attach(self, name, p):
        self.remote[name] = p
        self.event("peripheral", name)

    # -- life cycle
    def boot(self):
        self.gen += 1
        self.boots += 1
        self.on, self.crashed, self.queue, self.tasks = True, None, [], {}
        for s in self.open.values():
            s.clear()
        self.start = self.w.t
        self.lua = lupa.LuaRuntime(encoding="latin-1", unpack_returned_tuples=True, register_eval=False)
        self.timers = itertools.count(1)
        if self.turtle:
            self.lua.execute(self.turtle.LUA)
        host = self.lua.table_from({k: getattr(self, "h_" + k) for k in
            ("call result isDirect isHub isRemote remotes types hasType methods fslist exists isdir readonly getname getdir size free mkdir delete move "
             "copy combine read write canwrite id label setlabel clock epoch timer cancel queue power date http httpget size2 screen monitor bios crash").split()})
        if self.turtle:
            host["turtle"] = self.turtle.op
        self.resume = self.lua.eval("function(src, ...) return assert(load(src, '@host'))(...) end")(HOST, host, True)
        self.pump(None)

    def shutdown(self):
        self.on = False
        self.gen += 1

    def table(self, v):
        if isinstance(v, dict):
            return self.lua.table_from({k: self.table(x) for k, x in v.items()})
        if isinstance(v, (list, tuple)):
            return self.lua.table_from([self.table(x) for x in v])
        if lupa.lua_type(v) == "table":          # from another computer
            return self.lua.table_from({k: self.table(x) for k, x in v.items()})
        return v

    def event(self, *ev, delay=0):
        gen = self.gen
        frozen = [snapshot(x) for x in ev]
        self.w.at(self.w.t + delay, lambda: self.pump(frozen) if self.on and self.gen == gen else None)

    def pump(self, ev):
        t = self.lua.table_from({i + 1: self.table(x) for i, x in enumerate(ev or [])})
        t["n"] = len(ev or [])
        try:
            alive = self.resume(t)
        except PowerOff as e:
            alive = False
        if self.power:
            mode, self.power = self.power, None
            self.shutdown()
            if mode == "reboot":
                self.w.at(self.w.t + 1000, self.boot)
        elif not alive:
            self.on = False
    power = None

    # -- host API
    def h_call(self, owner, name, method, args):
        p = self.direct.get(name) if owner == "direct" else self.remote.get(name)
        if p is None:
            return ("error", "No peripheral attached")
        if method not in p.methods:
            return ("error", "No such method " + str(method))
        fn, main = p.methods[method]
        a = [args[i + 1] for i in range(int(args["n"]))]
        if main:
            tid = next(self.timers)
            gen = self.gen

            def later():
                if self.gen != gen or not self.on:
                    return
                still = self.direct.get(name) if owner == "direct" else self.remote.get(name)
                self.tasks[tid] = self.do(fn, a) if still is p else ("error", "No peripheral attached")
                self.pump(["task_complete", tid])
            self.w.at((self.w.t // TICK + 1) * TICK, later)
            return ("task", tid)
        return self.do(fn, a)

    def do(self, fn, a):
        try:
            r = fn(*a)
        except LuaError as e:
            return ("error", str(e))
        if isinstance(r, tuple):
            return ("ok",) + tuple(self.table(x) for x in r)
        return ("ok", self.table(r))

    def h_result(self, tid): return self.tasks.pop(tid)
    def h_isDirect(self, n): return n in self.direct or n in self.hubs
    def h_isHub(self, n): return n in self.hubs
    def h_isRemote(self, n): return n in self.remote
    def h_remotes(self): return self.table(list(self.remote))
    def h_types(self, n):
        if n in self.hubs: return ("modem", "peripheral_hub")
        p = self.find(n)
        return tuple(p.types) if p and len(p.types) > 1 else (p.types[0] if p else None)
    def h_hasType(self, n, t):
        if n in self.hubs: return t in ("modem", "peripheral_hub")
        p = self.find(n)
        return None if not p else t in p.types
    def h_methods(self, n):
        if n in self.hubs: return self.table(["getNamesRemote", "isWireless", "callRemote"])
        p = self.find(n)
        return None if not p else self.table(list(p.methods))

    def rom(self, p):
        return ROM / p if p == "rom" or p.startswith("rom/") else None
    def h_fslist(self, p):
        p = norm(p)
        r = self.rom(p)
        if r: return self.table(sorted(os.listdir(r))) if r.is_dir() else "/%s: Not a directory" % p
        if p not in self.dirs: return "/%s: No such file" % p
        pre = p + "/" if p else ""
        s = {x[len(pre):].split("/")[0] for x in list(self.files) + list(self.dirs) if x.startswith(pre) and x != p}
        if not p: s.add("rom")
        return self.table(sorted(s - {""}))
    def h_exists(self, p):
        p = norm(p); r = self.rom(p)
        return r.exists() if r else p in self.files or p in self.dirs
    def h_isdir(self, p):
        p = norm(p); r = self.rom(p)
        return r.is_dir() if r else p in self.dirs
    def h_readonly(self, p): return bool(self.rom(norm(p)))
    def h_getname(self, p): return norm(p).split("/")[-1] or "root"
    def h_getdir(self, p):
        p = norm(p)
        return ".." if not p else "/".join(p.split("/")[:-1])
    def h_size(self, p):
        p = norm(p); r = self.rom(p)
        return r.stat().st_size if r else len(self.files.get(p, ""))
    def h_free(self, p): return 1_000_000 - sum(max(500, len(v)) for v in self.files.values()) - 500 * len(self.dirs)
    def h_mkdir(self, p):
        parts = norm(p).split("/")
        for i in range(len(parts) + 1): self.dirs.add("/".join(parts[:i]))
    def h_delete(self, p):
        p = norm(p)
        self.files = {k: v for k, v in self.files.items() if k != p and not k.startswith(p + "/")}
        self.dirs = {d for d in self.dirs if d != p and not d.startswith(p + "/")} | {""}
    def h_move(self, a, b):
        e = self.h_copy(a, b)
        if not e: self.h_delete(a)
        return e
    def h_copy(self, a, b):
        a, b = norm(a), norm(b)
        if self.h_exists(b): return "/%s: File exists" % b
        if a not in self.files: return "/%s: No such file" % a
        self.h_mkdir("/".join(b.split("/")[:-1])); self.files[b] = self.files[a]
    def h_combine(self, t): return norm("/".join(t[i + 1] for i in range(int(t["n"]))))
    def h_read(self, p):
        p = norm(p); r = self.rom(p)
        if r: return r.read_bytes().decode("latin-1") if r.is_file() else None
        return self.files.get(p)
    def h_canwrite(self, p): return not self.rom(norm(p)) and norm(p) not in self.dirs
    def h_write(self, p, s):
        p = norm(p)
        self.h_mkdir("/".join(p.split("/")[:-1]))
        if len(s) > self.h_free("") + len(self.files.get(p, "")): return False
        self.files[p] = s
        return True
    def h_id(self): return self.id
    def h_label(self): return self.label
    def h_setlabel(self, s=None): self.label = s
    def h_clock(self): return (self.w.t - self.start) / 1000
    def h_epoch(self, kind="utc"): return EPOCH + self.w.t
    def h_timer(self, s):
        i = next(self.timers)
        gen = self.gen
        self.w.at(self.w.t + max(1, math.ceil(s * 20 - 1e-9)) * TICK, lambda: self.pump(["timer", i]) if self.on and self.gen == gen and i not in self.cancelled else None)
        return i
    cancelled = frozenset()
    def h_cancel(self, i): pass
    def h_queue(self, t): self.event(*[t[i + 1] for i in range(int(t["n"]))])
    def h_power(self, mode): self.power = mode
    def h_date(self, f=None, t=None):
        import time
        return time.strftime((f or "%c").lstrip("!"), time.gmtime(t if t is not None else (EPOCH + self.w.t) / 1000))
    def h_http(self): return self.http
    def h_httpget(self, url):
        body = self.w.web.get(url)
        if body is None: self.event("http_failure", url, "Not Found", delay=TICK); return
        self.lua.globals()["__body"] = body
        mk = self.lua.eval("function(d) local r = { readAll = function() return d end, close = function() end, getResponseCode = function() return 200 end } return r end")
        resp, gen = mk(body), self.gen
        def go():
            if self.gen == gen and self.on:
                t = self.lua.table_from({1: "http_success", 2: url, 3: resp, "n": 3}); self.resume(t)
        self.w.at(self.w.t + TICK, go)
    def h_size2(self): return self.size
    def h_screen(self, name, f): self.screens[name] = f
    def h_monitor(self, name):
        p = self.find(name)
        return p.size if p and "monitor" in p.types else None
    def h_bios(self): return (ROM / "bios.lua").read_bytes().decode("latin-1")
    def h_crash(self, e): self.crashed = e

    # -- user input
    KEYS = dict(space=32, enter=257, backspace=259, right=262, left=263, down=264, up=265, **{chr(c): c - 32 for c in range(97, 123)})
    def key(self, k, hold=None):
        code = self.KEYS[k]
        self.event("key", code, False)
        if len(k) == 1: self.event("char", k)
        self.w.at(self.w.t + int((hold or 0.05) * 1000), lambda: self.event("key_up", code))
    def type(self, text, enter=True):
        for ch in text: self.event("char", ch)
        if enter: self.event("key", 257, False); self.event("key_up", 257)
        self.w.run(0.3)
    def text(self, name="term"):
        if name not in self.screens: return ""
        return "\n".join(r.split("\1")[0].rstrip() for r in self.screens[name]()[0].split("\2"))
    def click(self, label, name="term", nth=0):
        """Click a piece of text on the screen."""
        hits = [(x, y) for y, row in enumerate(self.text(name).split("\n")) for x in range(len(row)) if row.startswith(label, x)]
        assert len(hits) > nth, "no %r on screen:\n%s" % (label, self.text(name))
        x, y = hits[nth]
        self.event("mouse_click", 1, x + 1, y + 1) if name == "term" else self.event("monitor_touch", name, x + 1, y + 1)
        self.w.run(0.3)
    def png(self, path, name="term", font=None, scale=2):
        rows, pal = self.screens[name]()
        pal = [int(float(c)) for c in pal.split(",")]
        write_png(path, [r.split("\1") for r in rows.split("\2")], pal, scale)


class PowerOff(Exception):
    pass


def snapshot(v):
    if lupa.lua_type(v) == "table":
        return {k: snapshot(x) for k, x in v.items()}
    return v


def read_png(path):
    d = pathlib.Path(path).read_bytes()
    i, idat, plte, trns = 8, b"", None, b""
    while i < len(d):
        n, = struct.unpack(">I", d[i:i + 4]); t = d[i + 4:i + 8]; b = d[i + 8:i + 8 + n]; i += 12 + n
        if t == b"IHDR": w, h, bd, ct = struct.unpack(">IIBB", b[:10])
        elif t == b"IDAT": idat += b
        elif t == b"PLTE": plte = b
        elif t == b"tRNS": trns = b
    ch = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[ct]
    raw, stride, bpp = zlib.decompress(idat), (w * ch * bd + 7) // 8, max(1, ch * bd // 8)
    prev, out, p = bytearray(stride), [], 0
    for _ in range(h):
        f, line = raw[p], bytearray(raw[p + 1:p + 1 + stride]); p += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0; b = prev[x]; c = prev[x - bpp] if x >= bpp else 0
            if f == 1: line[x] = (line[x] + a) & 255
            elif f == 2: line[x] = (line[x] + b) & 255
            elif f == 3: line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                q = a + b - c; pa, pb, pc = abs(q - a), abs(q - b), abs(q - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        prev = line
        row = []
        for x in range(w):
            if ct == 3:
                v = line[x] if bd == 8 else (line[x * bd // 8] >> (8 - bd - (x * bd) % 8)) & ((1 << bd) - 1)
                row.append(v < len(trns) and trns[v] > 127 or v >= len(trns))
            elif ct == 6: row.append(line[x * 4 + 3] > 127)
            elif ct == 4: row.append(line[x * 2 + 1] > 127)
            else: row.append(((line[x * bd // 8] >> (8 - bd - (x * bd) % 8)) & ((1 << bd) - 1)) > 0 if bd < 8 else line[x * ch] > 127)
        out.append(row)
    return out


FONT = None


def write_png(path, rows, pal, scale=2):
    global FONT
    if FONT is None:
        f = os.environ.get("CC_FONT")
        FONT = read_png(f) if f else False
    H, W = len(rows) * 9, len(rows[0][0]) * 6
    img = [bytearray(W * scale * 3) for _ in range(H * scale)]
    for r, (ch, fg, bg) in enumerate(rows):
        for c in range(len(ch)):
            F, B = (pal[int(k, 16)] for k in (fg[c], bg[c]))
            code = ord(ch[c])
            gx, gy = 1 + (code % 16) * 8, 1 + (code // 16) * 11
            for y in range(9):
                for x in range(6):
                    on = FONT and FONT[gy + y][gx + x]
                    v = F if on else B
                    px = bytes((v >> 16 & 255, v >> 8 & 255, v & 255)) * scale
                    for s in range(scale):
                        o = (c * 6 + x) * scale * 3
                        img[(r * 9 + y) * scale + s][o:o + len(px)] = px
    raw = b"".join(b"\0" + bytes(l) for l in img)
    k = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    pathlib.Path(path).write_bytes(b"\x89PNG\r\n\x1a\n" + k(b"IHDR", struct.pack(">IIBBBBB", W * scale, H * scale, 8, 2, 0, 0, 0)) + k(b"IDAT", zlib.compress(raw, 9)) + k(b"IEND", b""))
