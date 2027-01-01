"""Physics stand-in for the VNGR-LC1. Formulas for peripheral readings follow the
mod bytecode; the motion itself is only a plausible approximation."""
import math
from ccsim import Peripheral, LuaError, TICK

def qmul(a, b):
    ax, ay, az, aw = a; bx, by, bz, bw = b
    return (aw*bx + ax*bw + ay*bz - az*by, aw*by - ax*bz + ay*bw + az*bx, aw*bz + ax*by - ay*bx + az*bw, aw*bw - ax*bx - ay*by - az*bz)
def rot(q, v):
    x, y, z, w = qmul(qmul(q, (*v, 0)), (-q[0], -q[1], -q[2], q[3]))
    return x, y, z
def inv(q): return (-q[0], -q[1], -q[2], q[3])
def packed(x, y, z): return "%016x" % (((x & 0x3FFFFFF) << 38) | ((z & 0x3FFFFFF) << 12) | (y & 0xFFF))

FLAT = lambda x, z: (63, "minecraft:grass_block")

class Tank:
    """Built facing local -X. Offsets below are (forward, up, right) from the wheel centre at table height."""
    TABLE = 2.5
    def __init__(self, world, x=0.5, z=0.5, heading=0, ground=FLAT, polarity=None, lodestone=(100, 70, -50), nav_off=(-2, 0, 1),
                 optics=True, cable=True, fuel=20000):
        self.w, self.x, self.z, self.h, self.ground = world, x, z, heading, ground
        self.v, self.rate, self.engine_on = 0.0, 0.0, True
        self.lodestone, self.nav_off, self.nav_kind = lodestone, nav_off, "lodestone"
        self.engine_fuel, self.main, self.fluid = 3000, fuel, "petrochem:diesel"
        self.over, self.odo, self.maxslope, self.hits, self.swap = 0, 0, 0, 0, None
        self.players, self.nopivot = {}, False
        # wheel: name -> plot offset; the mapping reported by the user
        spots = [(7, 3), (7, 7), (11, 3), (11, 7), (14, 3), (14, 7)]
        relays = [7, 8, 9, 10, 11, 6]
        self.wheels, self.relays = {}, {}
        for i, (sx, sz) in enumerate(spots):
            self.wheels["wheel_mount_%d" % (9 + i)] = dict(x=20480000 + sx, y=70, z=20479984 + sz, relay="redstone_relay_%d" % relays[i],
                side="right" if relays[i] == 6 else "front", brake=0.0, steer=0.0, pol=(polarity or [1] * 6)[i], tire=True, f=(32 / 3 - sx), r=5 - sz, setb=0)
        for r in relays: self.relays["redstone_relay_%d" % r] = {}
        self.cannon = dict(cc=False, yaw=0.0, pitch=0.0, ty=0.0, tp=0.0, asm=True, fired=0, held=False, aims=0)
        self.lag = [None, None, -99]
        self.pose()
        self.optics = [("optical_sensor_0", (8, -1, 0), (1, 0, 0)), ("optical_sensor_1", (8, -1, -4), (0, -1, 0)), ("optical_sensor_2", (8, -1, 4), (0, -1, 0)),
            ("optical_sensor_3", (8, -1, -4), (1, 0, 0)), ("optical_sensor_4", (8, -1, 4), (1, 0, 0))][:optics if optics is not True else 5] if optics else []
        world.tickers.append(self.tick)

    # -- geometry
    def pose(self):
        H = math.radians(self.h)
        f, r = (math.sin(H), -math.cos(H)), (math.cos(H), math.sin(H))
        g = lambda a, b: self.ground(math.floor(self.x + f[0] * a + r[0] * b), math.floor(self.z + f[1] * a + r[1] * b))[0] + 1
        front, back = max(g(3.67, -2), g(3.67, 2)), max(g(-3.33, -2), g(-3.33, 2))
        self.pitch = math.atan2(front - back, 7)
        self.y = (front + back) / 2 + self.TABLE
        th = math.atan2(-math.cos(H), -math.sin(H))
        qy = (0, math.sin(th / 2), 0, math.cos(th / 2))
        qz = (0, 0, math.sin(-self.pitch / 2), math.cos(-self.pitch / 2))
        self.q = qmul(qy, qz)
    def point(self, f, u, r):
        a = rot(self.q, (-f, u, -r))
        return self.x + a[0], self.y + a[1], self.z + a[2]
    def modem_pos(self): return self.point(-1, 0, 1)

    def rpm(self, w):
        if not self.engine_on or self.engine_fuel <= 0: return 0
        return 64 * w["pol"] * (-1 if self.relays[w["relay"]].get(w["side"]) else 1)

    def tick(self, dt):
        ws = list(self.wheels.values())
        side = {-1: [], 1: []}
        for w in ws:
            d = (1 if self.rpm(w) > 0 else -1 if self.rpm(w) < 0 else 0) * (1 - w["brake"])
            side[-1 if w["r"] < 0 else 1].append(d)
        L, R = sum(side[-1]) / 3, sum(side[1]) / 3
        brake = sum(w["brake"] for w in ws) / 6
        want = 6 * (L + R) / 2
        step = (3 + 4 * brake) * dt
        self.v += max(-step, min(step, want - self.v))
        front = [w for w in ws if w["f"] > 3]
        ang = math.radians(sum(w["steer"] for w in front) / len(front) * 30)
        self.rate = self.v * math.tan(ang) / 3.67 + (0 if self.nopivot else (L - R) / 2 * 0.9)
        h = self.h + math.degrees(self.rate * dt)
        H = math.radians(h)
        nx, nz = self.x + math.sin(H) * self.v * dt, self.z - math.cos(H) * self.v * dt
        base = self.y - self.TABLE
        blocked = False
        for f in (-4, 0, 4, 7.6):
            for r in (-3.5, 0, 3.5):
                top, blk = self.ground(math.floor(nx + math.sin(H) * f + math.cos(H) * r), math.floor(nz - math.cos(H) * f + math.sin(H) * r))
                if top + 1 > base + 1.6: blocked = True
        if blocked and abs(self.v) > 0.01: self.hits += 1; self.v = 0
        elif not blocked:
            self.odo += math.hypot(nx - self.x, nz - self.z)
            self.x, self.z, self.h = nx, nz, h % 360
        for w in ws:
            top, blk = self.ground(math.floor(self.x + math.sin(H) * w["f"] + math.cos(H) * w["r"]), math.floor(self.z - math.cos(H) * w["f"] + math.sin(H) * w["r"]))
            if top + 1 < base - 3 or "water" in blk: self.over += 1
        self.pose()
        if self.engine_on and self.engine_fuel > 0: self.engine_fuel = max(0, self.engine_fuel - 2 * dt)
        if self.w.t - self.lag[2] >= 550:
            self.lag = [self.dist(), self.lag[0], self.w.t]
        c = self.cannon
        if c["cc"]:
            for a, b in (("yaw", "ty"), ("pitch", "tp")): c[a] += max(-1, min(1, c[b] - c[a]))

    # -- navigation table
    def table_pos(self): return self.point(*self.nav_off)
    def target(self):
        return (0.5, 64.5, 0.5) if self.nav_kind == "spawn" else tuple(c + .5 for c in self.lodestone)
    def dist(self): return math.dist(self.table_pos(), self.target())
    def rel(self):
        p, t = self.table_pos(), self.target()
        l = rot(inv(self.q), [t[i] - p[i] for i in range(3)])
        return (360 + math.degrees(math.atan2(l[2], l[0]))) % 360

    def ray(self, off, d):
        o = self.point(*off)
        v = rot(self.q, (-d[0], d[1], -d[2]))
        s = 0.5
        while s < 15:
            x, y, z = (o[i] + v[i] * s for i in range(3))
            top, b = self.ground(math.floor(x), math.floor(z))
            if y <= top + 1: return True, s, b
            s += 0.05
        return False, 15.0, "minecraft:air"

    def wheel_p(self, name):
        w = self.wheels[name]
        def brake(v): w["brake"] = round(v * 15) / 15; w["setb"] += 1
        def steer(v): w["steer"] = round(max(-1, min(1, v)) * 15) / 15
        return Peripheral("wheel_mount", dict(
            setBrake=(brake, True), setSteering=(steer, True), getBrake=(lambda: w["brake"], False), getSteering=(lambda: w["steer"], False),
            clearBrake=(lambda: brake(0), True), getSpeed=(lambda: self.rpm(w), False), hasTire=(lambda: w["tire"], False), getAngularVelocity=(lambda: self.v, False),
            isLiftedUp=(lambda: False, False), getExtension=(lambda: 0.3, False), getTouchingFriction=(lambda: 1.0, False), isOverstressed=(lambda: False, False),
            getSelfId=(lambda: packed(w["x"], w["y"], w["z"]), False)))

    def wire(self, c, engine="medium_engine_0", nav=True, assembler=True, hopper=False):
        c.hubs.add("back")
        c.pos = self.modem_pos
        for n in self.wheels: c.remote[n] = self.wheel_p(n)
        for n, st in self.relays.items():
            c.remote[n] = Peripheral("redstone_relay", dict(setOutput=((lambda s, v, st=st: st.__setitem__(s, bool(v))), False), getOutput=((lambda s, st=st: st.get(s, False)), False)))
        if nav:
            c.remote["navigation_table_0"] = Peripheral("navigation_table", dict(
                hasTarget=(lambda: self.nav_kind is not None, False), getTargetType=(lambda: "simulated:compass", False), getTargetMetadata=(lambda: {"kind": self.nav_kind}, False),
                getOrientation=(lambda: list(self.q), False), getRelativeAngle=(self.rel, False), getDistanceToTarget=(lambda: self.lag[0] or self.dist(), False),
                getVerticalOffsetToTarget=(lambda: self.target()[1] - self.table_pos()[1], False),
                getClosureRate=(lambda: ((self.lag[1] or self.lag[0] or 0) - (self.lag[0] or 0)) / 0.55, False), size=(lambda: 1, True), list=(lambda: [], True), pushItems=(lambda *a: 0, True)))
        if assembler: c.remote["physics_assembler_0"] = Peripheral("physics_assembler", dict(isAssembled=(lambda: True, True), getMass=(lambda: 412.0, True)))
        for n, off, d in self.optics:
            c.remote[n] = Peripheral("optical_sensor", dict(hasHit=(lambda o=off, d=d: self.ray(o, d)[0], False), getDistance=(lambda o=off, d=d: self.ray(o, d)[1], False),
                getBlock=(lambda o=off, d=d: self.ray(o, d)[2], False), getRange=(lambda: 15, False), setRange=(lambda n: None, True)))
        def tanks_e(): return [{"name": self.fluid, "amount": int(self.engine_fuel)}] if self.engine_fuel > 0 else []
        def tanks_m(): return [{"name": self.fluid if not self.swap else self.swap, "amount": int(self.main)}] if self.main > 0 else []
        def push(to, lim=None, fluid=None):
            if to != engine: raise LuaError("Target '%s' does not exist" % to)
            n = min(lim or 1e9, self.main, 4000 - int(self.engine_fuel)); self.main -= n; self.engine_fuel += n
            return int(n)
        c.remote[engine] = Peripheral([engine[:-2], "fluid_storage"], dict(tanks=(tanks_e, True), pushFluid=(lambda *a: 0, True), pullFluid=(lambda *a: 0, True)))
        c.remote["platinum_fluid_tank_0"] = Peripheral(["platinum_fluid_tank", "fluid_storage"], dict(tanks=(tanks_m, True), pushFluid=(push, True), pullFluid=(lambda *a: 0, True)))
        g = self.cannon
        def aim(y, p): g.update(ty=y, tp=p, aims=g["aims"] + 1)
        def fire(on):
            if on and not g["held"]: g["fired"] += 1
            g["held"] = on; return True
        c.remote["cannon_mount_0"] = Peripheral("cannon_mount", dict(setComputerControl=(lambda v: g.__setitem__("cc", v), True), isComputerControl=(lambda: g["cc"], True),
            setTargetAngles=(aim, True), fire=(fire, True), assemble=(lambda v: g.__setitem__("asm", v) or v, True),
            getInfo=(lambda: dict(computerControl=g["cc"], assembled=g["asm"], yaw=g["yaw"], pitch=g["pitch"], targetYaw=g["ty"], targetPitch=g["tp"], yawShaftSpeed=32, pitchShaftSpeed=32, x=20480007, y=72, z=20479989), True)))
        self.chest = {1: ["createbigcannons:ap_shell", 12], 2: ["minecraft:bread", 3], 3: ["createbigcannons:empty_autocannon_cartridge", 9], 4: ["createbigcannons:autocannon_cartridge", 50], 5: ["createbigcannons:machine_gun_round", 20]}
        self.hopper = []
        listing = lambda inv: {k: {"name": n, "count": q} for k, (n, q) in inv.items() if q}
        def put(to, slot, lim=64):
            if not to.startswith("minecraft:hopper"): raise LuaError("Target '%s' is not an inventory" % to)
            n = int(min(lim, self.chest[int(slot)][1])); self.chest[int(slot)][1] -= n
            self.hopper += [self.chest[int(slot)][0]] * n
            return n
        c.remote["minecraft:chest_0"] = Peripheral(["minecraft:chest", "inventory"], dict(size=(lambda: 27, True), list=(lambda: listing(self.chest), True), pushItems=(put, True)))
        if hopper: c.remote["minecraft:hopper_0"] = Peripheral(["minecraft:hopper", "inventory"], dict(size=(lambda: 5, True), list=(lambda: {i + 1: {"name": n, "count": self.hopper.count(n)} for i, n in enumerate(sorted(set(self.hopper)))}, True), pushItems=(lambda *a: 0, True)))
        c.remote["player_detector_0"] = Peripheral("player_detector", dict(getOnlinePlayers=(lambda: list(self.players), True),
            getPlayer=(lambda n, *a: dict(zip("xyz", self.players[n])) if n in self.players else {}, True)))
        c.modem("modem_3")
        return c
