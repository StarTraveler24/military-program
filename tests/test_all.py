"""Run with: python tests/test_all.py   (see tests/README.md)"""
import math, pathlib, sys, traceback
from ccsim import *
from tank import *
sys.stdout.reconfigure(encoding="utf8")
SRC = pathlib.Path(__file__).resolve().parent.parent / "MCNet_Vehicle_OS"
SHOTS = pathlib.Path(os.environ["SHOTS"]) if os.environ.get("SHOTS") else None
BASE = "https://raw.githubusercontent.com/StarTraveler24/military-program/main/MCNet_Vehicle_OS/"
CODE = None

def put(c, src, dst): c.h_mkdir("/".join(dst.split("/")[:-1])); c.files[dst] = src.read_bytes().decode("latin-1")
def install(c, role):
    for f in SRC.glob("*.lua"): put(c, f, "mcnet/" + f.name)
    for f in (SRC / "modules").glob("*.lua"): put(c, f, "mcnet/modules/" + f.name)
    put(c, SRC / "startup.lua", "startup.lua"); c.files["mcnet/role"] = role
def lua(v):
    if isinstance(v, dict): return "{" + ",".join("[%s]=%s" % (lua(k), lua(x)) for k, x in v.items()) + "}"
    if isinstance(v, list): return "{" + ",".join(map(lua, v)) + "}"
    if isinstance(v, bool): return str(v).lower()
    return '"%s"' % v if isinstance(v, str) else repr(v)
def new_code():
    r = lupa.LuaRuntime(encoding="latin-1"); r.execute("os.epoch=function() return %d end" % random.randrange(10**12)); r.execute("os.getComputerID=function() return 1 end")
    r.execute("math.randomseed(%d)" % random.randrange(10**8))
    return r.execute((SRC / "modules/authentication.lua").read_text(encoding="utf8")).newCode()

def setup(tank_kw=None, cfg=None, hq=True, **wire):
    w = World(); t = Tank(w, **(tank_kw or {})); code = new_code()
    v = w.computer(5); t.wire(v, **wire); install(v, "vehicle")
    fwd = lambda x: x["pol"] < 0        # relay output that gives forward drive
    base = dict(code=code, home={"x": 0, "z": 0}, lodestone=dict(zip("xyz", t.lodestone)), navOffset=dict(f=t.nav_off[0], u=0, r=t.nav_off[2]), modemOffset=dict(f=-1, u=0, r=1), tableHeight=2.5,
        gears=[dict(relay=x["relay"], side=x["side"], wheels={n: fwd(x)}) for n, x in t.wheels.items()],
        sensors=[dict(name=n, dir="front" if d[0] else "down", f=o[0], u=o[1], r=o[2], base=1.5) for n, o, d in t.optics])
    base.update(cfg or {})
    v.files["mcnet/data/config.dat"] = lua(base); v.h_mkdir("mcnet/data")
    v.boot()
    h = None
    if hq:
        h = w.computer(1, pos=lambda: (40, 70, 40)); h.modem("top", True); install(h, "command")
        h.files["mcnet/data/hq.dat"] = lua(dict(fleet=[dict(code=code, name="VNGR-LC1")], routes={})); h.h_mkdir("mcnet/data")
        h.boot()
    w.run(8)
    return w, t, v, h
def state(v): return v.text().split("\n")[0].split("  ", 1)[1].strip()
def page(h, n): h.click(n)
def go(h, *pts):
    page(h, "Missions"); h.click("Clear")
    for x, z in pts: h.click("Add X Z"); h.type("%d %d" % (x, z))
def dead(c): return c.crashed or "crash" in c.files.get("mcnet/data/events.log", "")
def log(v): return v.files.get("mcnet/data/events.log", "")

TESTS = []
def test(f): TESTS.append(f); return f

@test
def crypto_matches_reference():
    import hashlib, hmac
    r = lupa.LuaRuntime(encoding="latin-1"); r.execute("os.epoch=function() return 1 end os.getComputerID=function() return 1 end")
    a = r.execute((SRC / "modules/authentication.lua").read_text(encoding="utf8"))
    for n in (0, 1, 55, 56, 63, 64, 65, 119, 120, 1000):
        s = bytes(random.randrange(256) for _ in range(n)); d = s.decode("latin-1")
        assert a.sha256(d).encode("latin-1") == hashlib.sha256(s).digest(), n
        assert a.hmac("k" * n, d).encode("latin-1") == hmac.new(b"k" * n, s, hashlib.sha256).digest()
    c = a.newCode(); assert a.cleanCode(c.lower()) and a.cleanCode(c[:-1] + ("A" if c[-1] != "A" else "B"))[0] is None

@test
def boots_parked_with_brakes_on():
    w, t, v, h = setup()
    assert not dead(v), v.crashed or log(v)
    assert not dead(h), h.crashed
    assert state(v) == "PARKED", v.text()
    assert all(x["brake"] == 1 for x in t.wheels.values()) and t.odo < 0.01
    assert "PARKED" in h.text() and "9%" in h.text() or "100%" in h.text(), h.text()

@test
def position_is_exact_at_any_heading_and_slope():
    for hd in (0, 37, 90, 145, 200, 271, 330):
        for g in (FLAT, lambda x, z: (63 + (x + z) // 4 % 3, "minecraft:stone")):
            w, t, v, _ = setup(dict(heading=hd, x=300.5, z=-120.5, ground=g), hq=False)
            line = v.text().split("\n")[3]
            x, y, z = [float(n) for n in line.split("Position")[1].split("(")[0].split(",")]
            assert abs(x - t.x) < 1.01 and abs(z - t.z) < 1.01 and abs(y - t.y) < 1.01, (hd, line, t.x, t.y, t.z)
            assert abs((float(v.text().split("Heading")[1].split()[0]) - hd + 180) % 360 - 180) < 1.01

@test
def manual_drive_and_deadman():
    w, t, v, h = setup()
    page(h, "Drive"); h.click("Take control"); w.run(1)
    assert state(v) == "MANUAL", (state(v), h.text())
    h.key("w", 4); w.run(4)
    assert t.v > 3 and t.z < -4, (t.v, t.z)
    if SHOTS: h.png(SHOTS / "hq_drive.png")
    w.run(3); assert abs(t.v) < 0.05, t.v
    z = t.z; h.key("s", 3); w.run(3.5); assert t.v < -0.5 or t.z > z + 1, (t.v, t.z)
    w.run(3)
    hd = t.h; h.key("w", 3); h.key("d", 3); w.run(3); assert 5 < (t.h - hd) % 360 < 180, (hd, t.h)
    w.run(3); hd = t.h; h.key("e", 3); w.run(3); assert 5 < (t.h - hd) % 360 < 180, "pivot"
    # headquarters dies while the key is down
    w.run(2); h.key("w", 60); w.run(3); assert t.v > 2
    h.shutdown(); w.run(2.5); assert abs(t.v) < 0.1, t.v
    w.run(5); assert state(v) == "PAUSED" and "link lost" in v.text(), v.text()

@test
def emergency_stop_preempts_and_locks():
    w, t, v, h = setup()
    go(h, (0, -80)); h.click("Go", nth=0); w.run(8)
    assert state(v) == "NAVIGATE" and t.v > 1, (state(v), v.text(), h.text())
    h.click("E-STOP"); w.run(0.3); assert all(x["brake"] == 1 for x in t.wheels.values()), [x["brake"] for x in t.wheels.values()]
    w.run(3); assert state(v) == "EMERGENCY STOP" and abs(t.v) < 0.01
    odo = t.odo
    page(h, "Drive"); h.click("Take control"); w.run(1); h.key("w", 2); w.run(3); assert t.odo - odo < 0.01
    page(h, "Missions"); h.click("Resume"); w.run(3); assert state(v) == "EMERGENCY STOP"
    h.click("Clear"); h.click("Yes") if "Yes" in h.text() else None
    w.run(2)
    if state(v) != "PARKED": h.click("Clear", nth=0); h.click("Yes"); w.run(2)
    w.run(4); assert state(v) == "PARKED" and t.odo - odo < 0.01, (state(v), h.text())

@test
def drives_to_waypoints_and_parks():
    w, t, v, h = setup(dict(heading=90))
    go(h, (40, -30), (-20, -50))
    if SHOTS: h.png(SHOTS / "hq_missions.png")
    h.click("Go", nth=0)
    seen = []
    def near(): 
        if math.hypot(t.x - 40, t.z + 30) < 4: seen.append(1)
        return state(v) == "PARKED" and w.t > 15000
    assert w.run(150, near), (state(v), t.x, t.z, log(v)[-600:])
    w.run(3); assert seen and math.hypot(t.x + 20, t.z + 50) < 5 and abs(t.v) < .05, (t.x, t.z)
    assert t.hits == 0

@test
def brake_keeps_route_for_resume():
    w, t, v, h = setup()
    go(h, (0, -80)); h.click("Go", nth=0); w.run(8)
    h.click("Brake"); w.run(3)
    assert state(v) == "PAUSED" and abs(t.v) < .05, v.text()
    h.click("Resume"); w.run(6)
    assert state(v) == "NAVIGATE" and t.v > 1, log(v)

@test
def blind_contact_replans():
    # A post ignored by the optical filter hits the nose.
    def post(x, z):
        return (68, "minecraft:stone") if -2 <= x <= 2 and z == -21 else FLAT(x, z)
    w, t, v, h = setup(dict(x=0, z=0))
    t.ground = post
    ray = t.ray
    def filtered(off, direction):
        hit, dist, name = ray(off, direction)
        if name == "minecraft:stone":
            return (False, 15, "minecraft:air") if direction[0] else (True, 1.5, "minecraft:grass_block")
        return hit, dist, name
    t.ray = filtered
    go(h, (0, -65)); h.click("Go", nth=0)
    w.run(160, lambda: w.t > 20000 and state(v) == "PARKED")
    assert t.hits and "stuck" in log(v), (t.hits, log(v))
    assert state(v) == "PARKED" and math.hypot(t.x, t.z+65) < 5, (t.x,t.z,log(v))
    assert "EMERGENCY_STOP" not in log(v) and not dead(v)

@test
def scanner_damage_and_repairs():
    w, t, v, h = setup()
    hull = [dict(x=x,y=0,z=z,name="minecraft:iron_block") for x in range(-5,5) for z in range(-5,5)]
    blocks = hull[:]
    v.attach("geo_scanner_0", Peripheral("geo_scanner", dict(scanBlocks=(lambda radius: blocks, True))))
    w.run(10)
    assert "mcnet/data/hull.dat" in v.files, log(v)
    go(h, (0, -200)); h.click("Go", nth=0); w.run(6)
    blocks = []
    w.run(5)
    assert state(v) == "NAVIGATE" and "Hull scan unavailable" in log(v), log(v)
    blocks = hull[7:]
    w.run(12)
    assert "7/100 missing" in v.text() and 0 < t.v < 2.5, (v.text(),t.v)
    blocks = hull[25:]
    w.run(10)
    assert state(v) == "PAUSED" and abs(t.v) < .05, v.text()
    h.click("Resume"); w.run(2)
    assert state(v) == "PAUSED"
    blocks = hull
    w.run(6); h.click("Resume"); w.run(6)
    assert state(v) == "NAVIGATE" and t.v > 2, (v.text(),log(v))

@test
def routes_around_a_wall_it_cannot_see_beforehand():
    wall = lambda x, z: (68, "minecraft:stone_bricks") if -25 <= z <= -22 and -12 <= x <= 14 else (63, "minecraft:grass_block")
    w, t, v, h = setup(dict(ground=wall))
    go(h, (0, -60)); h.click("Go", nth=0)
    w.run(20)
    if SHOTS: page(h, "Map"); h.click(" - "); w.run(2); h.png(SHOTS / "hq_map.png")
    ok = w.run(280, lambda: state(v) == "PARKED")
    assert ok and math.hypot(t.x, t.z + 60) < 5, (state(v), t.x, t.z, t.h, log(v)[-900:])
    assert t.hits == 0, t.hits

@test
def falls_back_to_wide_turns_when_pivoting_fails():
    w, t, v, h = setup(dict(heading=90)); t.nopivot = True
    go(h, (0, -60)); h.click("Go", nth=0)
    assert w.run(200, lambda: w.t > 20000 and state(v) == "PARKED") and math.hypot(t.x, t.z + 60) < 5, (state(v), t.x, t.z, log(v)[-600:])
    assert "wide turns" in log(v)

@test
def one_front_sensor_still_gets_around_a_wall():
    wall = lambda x, z: (68, "minecraft:stone_bricks") if -25 <= z <= -22 and -12 <= x <= 14 else (63, "minecraft:grass_block")
    w, t, v, h = setup(dict(ground=wall, optics=3))
    go(h, (0, -60)); h.click("Go", nth=0)       # may brush the wall with a corner
    assert w.run(300, lambda: w.t > 20000 and state(v) == "PARKED") and math.hypot(t.x, t.z + 60) < 5, (state(v), t.x, t.z)

@test
def stops_before_a_cliff_and_water():
    for name, g in (("cliff", lambda x, z: (63 if z > -20 else 50, "minecraft:stone")), ("water", lambda x, z: (63, "minecraft:stone") if z > -20 else (62, "minecraft:water"))):
        w, t, v, h = setup(dict(ground=g))
        go(h, (0, -60)); h.click("Go", nth=0)
        w.run(180)
        assert t.over == 0, (name, t.over, t.x, t.z, "a wheel left the ground")
        assert state(v) in ("PAUSED", "RECOVERY", "NAVIGATE"), state(v)
        w.run(200); assert state(v) == "PAUSED", (name, state(v), log(v)[-500:])

@test
def refuses_unsurveyed_ground_without_sensors():
    w, t, v, h = setup(dict(optics=False))
    go(h, (0, -60)); h.click("Go", nth=0); w.run(40)
    assert state(v) == "PAUSED" and t.odo < 1 and "not surveyed" in v.text(), v.text()

@test
def one_down_sensor_is_not_enough_for_unsurveyed_ground():
    w, t, v, h = setup(); v.detach("optical_sensor_2")
    go(h, (0, -60)); h.click("Go", nth=0); w.run(20); assert state(v) == "PAUSED" and t.odo < 1, state(v)

@test
def patrol_loops_until_paused_and_resumes():
    w, t, v, h = setup()
    go(h, (0, -30), (0, 5)); h.click("Patrol"); w.run(100)
    assert state(v) in ("PATROL", "RECOVERY") and t.odo > 60, (state(v), t.odo, log(v)[-600:])
    h.click("Pause"); w.run(4); assert state(v) == "PAUSED" and abs(t.v) < .05
    odo = t.odo; h.click("Resume"); w.run(15); assert state(v) == "PATROL" and t.odo > odo + 5, (state(v), h.text())

@test
def link_loss_stops_mission_and_never_auto_resumes():
    w, t, v, h = setup()
    go(h, (0, -200)); h.click("Go", nth=0); w.run(8); assert t.v > 1
    w.modem_drop = lambda a, b: True
    w.run(10); assert state(v) == "PAUSED" and abs(t.v) < .05
    if SHOTS: h.png(SHOTS / "hq_offline.png")
    assert "OFFLINE" in h.text()
    w.modem_drop = None; w.run(20); assert state(v) == "PAUSED" and abs(t.v) < .05
    assert "OFFLINE" not in h.text()

@test
def survives_heavy_packet_loss():
    w, t, v, h = setup()
    w.modem_drop = lambda a, b: w.rng.random() < 0.3
    go(h, (0, -40)); h.click("Go", nth=0); w.run(10)
    assert state(v) == "NAVIGATE" or w.run(10, lambda: state(v) == "NAVIGATE"), h.text()
    assert w.run(120, lambda: state(v) == "PARKED"), (state(v), log(v)[-300:])

@test
def forged_and_replayed_messages_are_ignored():
    w, t, v, h = setup()
    page(h, "Drive"); h.click("Take control"); w.run(1); h.key("w", 1); w.run(1.5)
    packets = [(c, snapshot(m)) for i, c, m in w.sniffed if i == 1]
    h.click("Park"); w.run(3); assert state(v) == "PARKED"
    odo = t.odo
    e = w.computer(66); e.modem("top", True); e.boot(); w.run(1)
    for c, m in packets: v.event("modem_message", "modem_3", c, c, m, 50)
    for c, m in packets[-5:]:
        m = dict(m); m["t"] = EPOCH + w.t; v.event("modem_message", "modem_3", c, c, m, 50)
    for junk in (None, 5, "x", {}, {"p": "mcnet1"}, {"p": "mcnet1", "d": "H", "t": EPOCH + w.t, "n": 1, "c": "zz", "m": "yy"}, {"p": "mcnet1", "d": "H", "t": "a", "n": {}, "c": 1, "m": 2}):
        v.event("modem_message", "modem_3", packets[0][0], 1, junk, 50)
    w.run(3)
    assert state(v) == "PARKED" and t.odo - odo < .01 and not dead(v), log(v)
    assert not any("PARKED" in str(m) or "VNGR" in str(m) for _, _, m in w.sniffed), "plaintext on air"

@test
def reboot_mid_drive_comes_back_parked():
    w, t, v, h = setup()
    go(h, (0, -300)); h.click("Go", nth=0); w.run(8); assert t.v > 1
    v.shutdown(); w.run(1); v.boot(); w.run(5)
    assert state(v) == "PARKED" and abs(t.v) < .05 and "last state NAVIGATE" in log(v), log(v)

@test
def terminate_applies_brakes():
    w, t, v, h = setup()
    go(h, (0, -300)); h.click("Go", nth=0); w.run(8); assert t.v > 1
    v.event("terminate"); w.run(4)
    assert abs(t.v) < .05 and "Brakes are on" in v.text(), v.text()

@test
def losing_a_wheel_relay_or_table_stops():
    for n in ("wheel_mount_9", "redstone_relay_7", "navigation_table_0"):
        w, t, v, h = setup()
        go(h, (0, -300)); h.click("Go", nth=0); w.run(8); assert t.v > 1
        p = v.remote[n]; v.detach(n); w.run(4)
        assert state(v) == "EMERGENCY STOP" and abs(t.v) < 1 and sum(x["brake"] for x in t.wheels.values()) >= 5, (n, state(v), t.v, log(v))

@test
def low_fuel_returns_home_and_wrong_fuel_is_not_mixed():
    w, t, v, h = setup(dict(fuel=20000))
    go(h, (0, -150)); h.click("Go", nth=0); w.run(12); assert state(v) == "NAVIGATE", (state(v), log(v))
    t.main = 100; t.engine_fuel = 2000
    assert w.run(12, lambda: state(v) == "RETURN TO BASE"), (state(v), log(v)[-400:])
    assert w.run(120, lambda: state(v) == "PARKED"), (state(v), t.x, t.z, log(v)[-600:])
    assert math.hypot(t.x, t.z) < 5
    t.main, t.swap, t.engine_fuel = 9000, "petrochem:gasoline", 1000; w.run(15)
    assert t.main == 9000 and "wrong fuel" in v.text(), v.text()

@test
def refuels_and_learns_consumption():
    w, t, v, h = setup()
    w.run(700); assert t.engine_fuel > 2400 and t.main < 20000
    page(h, "Fuel")
    if SHOTS: h.png(SHOTS / "hq_fuel.png")
    use = float(h.text().split("Use")[1].split()[0]); assert abs(use - 2) < 0.1, h.text()

@test
def equipment_needs_arming_and_disarms_itself():
    w, t, v, h = setup(); g = t.cannon
    page(h, "Equip"); h.click("Yaw +"); h.click("FIRE"); w.run(2); assert g["aims"] == 0 and g["fired"] == 0
    h.click("SAFE - arm"); h.click("Yes"); w.run(2); assert g["cc"]
    if SHOTS: h.png(SHOTS / "hq_equipment.png")
    h.click("Yaw +"); w.run(2); h.click("FIRE"); w.run(2); assert g["aims"] == 1 and g["fired"] == 1 and not g["held"], g
    g["cc"] = False; h.click("Yaw +"); w.run(2); assert g["cc"], "control restored after shaft speed change"
    go(h, (0, -100)); h.click("Go", nth=0); w.run(3); assert not g["cc"] and state(v) == "NAVIGATE", (state(v), g)
    page(h, "Equip"); h.click("SAFE - arm"); h.click("Yes"); w.run(1.5); assert not g["cc"]
    t.players = {"Enemy": (t.x + 5, t.y, t.z - 14)}; w.run(5); assert g["fired"] == 1, "player presence fired the cannon"
    h.click("E-STOP"); w.run(2); h.click("SAFE - arm"); h.click("Yes"); w.run(2); assert not g["cc"] and g["fired"] == 1

@test
def hopper_is_kept_filled_with_usable_rounds_only():
    w, t, v, h = setup(hopper=True); w.run(4)
    ok = {"createbigcannons:autocannon_cartridge", "createbigcannons:machine_gun_round"}
    assert len(t.hopper) == 32 and set(t.hopper) <= ok and t.cannon["fired"] == 0 and not t.cannon["cc"], t.hopper
    del t.hopper[:10]; w.run(4); assert len(t.hopper) == 32
    page(h, "Equip"); assert "Feed hopper: 32" in h.text(), h.text()
    if SHOTS: h.png(SHOTS / "hq_equipment.png")
    h.click("Reload now"); w.run(2); assert len(t.hopper) > 32 and set(t.hopper) <= ok, (len(t.hopper), h.text())
    del t.hopper[:]; w.run(6); del t.hopper[:]; w.run(6); assert t.chest[1][1] == 12 and t.chest[2][1] == 3 and t.chest[3][1] == 9
    assert not dead(v), log(v)

@test
def no_hopper_means_no_reload_and_no_errors():
    w, t, v, h = setup(); w.run(6); page(h, "Equip"); assert "Feed hopper" not in h.text() and "Reload" not in h.text() and t.hopper == [] and not dead(v)

@test
def armed_equipment_goes_safe_on_link_loss():
    w, t, v, h = setup()
    page(h, "Equip"); h.click("SAFE - arm"); h.click("Yes"); w.run(2); assert t.cannon["cc"]
    h.shutdown(); w.run(8); assert not t.cannon["cc"]

@test
def waits_for_a_player_in_the_way():
    w, t, v, h = setup()
    go(h, (0, -60)); h.click("Go", nth=0); w.run(5)
    t.players = {"Bob": (t.x, t.y - 2, t.z - 18), "Driver": (t.x, t.y, t.z)}; w.run(8)
    p = t.players["Bob"]; assert abs(t.v) < .05 and t.z - 8 > p[2], (t.v, t.z, p)
    t.players = {"Driver": (t.x, t.y, t.z)}; w.run(5); assert t.v > 1, "passenger must not block"

@test
def gps_backup_works_from_wired_modem():
    w, t, v, h = setup(dict(x=30.5, z=20.5, heading=60), cfg=dict(positionSource="gps"))
    for i, p in enumerate([(0, 100, 0), (80, 100, 0), (0, 100, 80), (0, 140, 0)]):
        c = w.computer(100 + i, pos=lambda p=p: p); c.modem("top", True); c.boot(); w.run(.5); c.type("gps host %d %d %d" % p)
    w.run(6); assert "(gps)" in v.text(), v.text()
    x, y, z = [float(n) for n in v.text().split("Position")[1].split("(")[0].split(",")]
    assert abs(x - t.x) < 1.1 and abs(z - t.z) < 1.1

@test
def ordinary_compass_is_rejected():
    w = World(); t = Tank(w)
    w, t, v, h = setup(); t.nav_kind = "spawn"; w.run(3); assert "not bound to a lodestone" in v.text(), v.text()

@test
def two_vehicles_one_headquarters():
    w, t, v, h = setup()
    code = new_code(); t2 = Tank(w, x=60.5, z=0.5); v2 = w.computer(9); t2.wire(v2); install(v2, "vehicle")
    v2.files["mcnet/data/config.dat"] = v.files["mcnet/data/config.dat"].replace(h.files["mcnet/data/hq.dat"].split('"')[5] if False else [s for s in v.files["mcnet/data/config.dat"].split('"') if len(s) == 24 and s.count("-") == 4][0], code).replace("VNGR-LC1", "VNGR-LC2")
    v2.h_mkdir("mcnet/data"); v2.boot(); w.run(3)
    page(h, "Fleet"); h.click("Add vehicle"); h.type("AAAA-BBBB"); assert "20 characters" in h.text()
    h.click("Add vehicle"); h.type(code.lower()); w.run(4)
    assert "VNGR-LC2" in h.text() and h.text().count("PARKED") >= 3, h.text()
    if SHOTS: h.png(SHOTS / "hq_fleet.png")
    page(h, "Drive"); h.click("Take control"); w.run(1); h.key("w", 3); w.run(4)
    assert t2.odo > 3 and t.odo < .01, (t.odo, t2.odo)
    page(h, "Fleet"); h.click("STOP ALL"); w.run(2); assert state(v) == state(v2) == "EMERGENCY STOP"

@test
def calibration_finds_mixed_wiring_without_moving():
    pol = [1, -1, -1, 1, 1, -1]
    w = World(); t = Tank(w, polarity=pol, heading=30, x=12.5, z=-7.5); t.engine_on = False; v = w.computer(5); t.wire(v)
    t.relays["redstone_relay_7"]["front"] = True
    install(v, "vehicle"); v.files["mcnet/role"] = "none"; del v.files["startup.lua"]
    v.boot(); w.run(1); v.type("/mcnet/vehicle_calibration.lua first"); w.run(1)
    def step(*answers):
        for a in answers: v.type(a); w.run(1.5)
    step(""); assert "faces -x" in v.text(), v.text(); step("", ""); assert "Not turning" in v.text(), v.text(); t.engine_on = True; step("y")
    w.run(25); assert "All 6 wheels matched" in v.text(), v.text()
    if SHOTS: v.png(SHOTS / "calibration.png")
    step("")
    assert t.wheels["wheel_mount_9"]["steer"] > 0.7 and t.wheels["wheel_mount_13"]["steer"] < -0.5; step("y", "")
    step("1", "100", "70", "-50", "-2", "1"); assert "12.5, 66.5, -7.5" in v.text() and "north-east (30)" in v.text(), v.text()
    step("y", "63", "")
    step("front", "10", "-1", "-1", "0"); step("down", "10", "-5", "-1"); step("down", "10", "3", "-1"); step("front", "10", "-5", "-1", "0"); step("front", "10", "3", "-1", "0", "")
    step("Tiger", "n"); assert "Pairing code" in v.text(); step("")
    assert t.odo < .01, "moved during calibration"
    c = lupa.LuaRuntime().execute("return " + v.files["mcnet/data/config.dat"])
    assert abs(c.tableHeight - 2.5) < .05 and c.name == "Tiger" and len(c.sensors) == 5 and c.sensors[1].f == 8, v.files["mcnet/data/config.dat"]
    step("7", "y"); w.run(14); assert "Saved speed" in v.text(), v.text(); step("")
    assert t.odo > 15; step("q")
    v.files["mcnet/role"] = "vehicle"; put(v, SRC / "startup.lua", "startup.lua"); v.type("reboot"); w.run(6); assert state(v) == "PARKED" and "Tiger" in v.text()
    v.key("m"); w.run(1); v.key("w", 3); w.run(3); assert t.v > 2, (t.v, v.text())
    w.run(3); assert abs(t.v) < .05

@test
def installers_work_online_and_offline():
    w = World()
    for f in list(SRC.glob("*.lua")) + list((SRC / "modules").glob("*.lua")): w.web[BASE + f.relative_to(SRC).as_posix()] = f.read_bytes().decode("latin-1")
    h = w.computer(1); h.modem("top", True); h.files["startup.lua"] = "print('mine')"; h.boot(); w.run(1); h.type("wget run %sinstall_vehicle_command.lua" % BASE); w.run(12)
    assert "Add vehicle" in h.text() and h.files["startup.lua.old"] == "print('mine')", h.text()
    t = Tank(w); v = w.computer(5, http=False); t.wire(v); put(v, SRC / "offline/offline_vehicle.lua", "offline_vehicle.lua"); v.boot(); w.run(1)
    v.type("offline_vehicle"); w.run(2); assert "Press Enter to set it up" in v.text(), v.text(); v.type(""); w.run(1); assert "1. Hardware" in v.text(), v.text()
    x = w.computer(7); x.boot(); w.run(1); x.type("wget run %sinstall_scout.lua" % BASE); w.run(8); assert "for a turtle" in x.text(), x.text()

@test
def diagnostics_program_runs():
    w, t, v, h = setup(hq=False); v.event("terminate"); w.run(1); v.type("/mcnet/vehicle_diagnostics.lua"); w.run(4)
    r = v.files.get("mcnet/data/report.txt", ""); assert "FAIL" not in r and "PASS Position" in r and "setBrake" in r, v.text() + r[:1500]

@test
def interface_fits_other_screen_sizes():
    w, t, v, h = setup(); h.hubs.add("back"); h.monitor("monitor_0", 79, 38); h.remote["monitor_0"] = h.direct.pop("monitor_0"); h.event("peripheral", "monitor_0"); h.monitor("left", 29, 12); h.event("peripheral", "left"); w.run(3); assert not dead(h), log(h)
    for n in ("monitor_0", "left"):
        for _ in range(8):
            assert "Page error" not in h.text(n), h.text(n)
            if n == "left": h.click(">", n)
            else: pass
            w.run(.5)
    for p in ("Map", "Drive", "Missions", "Equip", "Fuel", "Diag", "Setup", "Fleet"):
        page(h, p); h.click(" " + p, "monitor_0"); w.run(4)
        for n in ("term", "monitor_0"): assert "Page error" not in h.text(n), h.text(n)
        if SHOTS and p in ("Diag", "Setup"): h.png(SHOTS / ("hq_%s.png" % p.lower()))
    page(h, "Setup"); h.click("+"); w.run(2); assert ": done" in h.text(), h.text()
    assert not dead(h)

@test
def scout_survey_reaches_vehicle_map():
    import scoutsim
    w, t, v, h = setup(dict(optics=False))
    code = new_code(); s = w.computer(20, turtle=scoutsim.Turtle(0, 68, -90, lambda x, z: t.ground(x, z))); s.pos = lambda: (s.turtle.x, s.turtle.y, s.turtle.z)
    s.modem("right", True); s.direct["left"] = Peripheral("geo_scanner", dict(scanBlocks=(s.turtle.scan, True)))
    install(s, "scout"); s.files["mcnet/data/scout.dat"] = lua(dict(code=code, name="Scout")); s.h_mkdir("mcnet/data"); s.boot(); w.run(1)
    page(h, "Fleet"); h.click("Add vehicle"); h.type(code); w.run(3)
    s.turtle.x, s.turtle.z = -24, -90
    s.type("1")
    for a in ("-24", "68", "-90", "south", "48", "112"): s.type(a)
    assert w.run(400, lambda: "survey finished" in s.text()), s.text()
    w.run(40); h.click(">"); assert "VNGR" in h.text().split("\n")[1], h.text()
    if SHOTS: page(h, "Map"); h.click(" - "); w.run(2); h.png(SHOTS / "hq_map_surveyed.png")
    go(h, (0, -60)); h.click("Go", nth=0); w.run(5); assert w.run(120, lambda: state(v) == "PARKED" and t.odo > 20), (state(v), v.text(), log(v)[-400:])
    assert math.hypot(t.x, t.z + 60) < 5

if __name__ == "__main__":
    import subprocess
    if sys.argv[1:2] == ["--one"]:              # one process per test keeps the Lua runtimes apart
        f = globals()[sys.argv[2]]; random.seed(7)
        try: f()
        except Exception as e:
            line = [x for x in traceback.extract_tb(e.__traceback__) if "test_all" in x.filename][-1].lineno
            print("line %d: %s: %s" % (line, type(e).__name__, str(e)[:2500]), flush=True); os._exit(1)
        os._exit(0)
    pick, bad, ran = sys.argv[1:], 0, 0
    for f in TESTS:
        if pick and not any(p in f.__name__ for p in pick): continue
        r = subprocess.run([sys.executable, __file__, "--one", f.__name__], capture_output=True, encoding="utf8")
        ran += 1; bad += r.returncode != 0
        print("PASS" if r.returncode == 0 else "FAIL", f.__name__, (r.stdout + r.stderr).strip() if r.returncode else "", flush=True)
    print("%d run, %d failed" % (ran, bad)); sys.exit(bad > 0)
