#!/usr/bin/env python3
"""Measure tank configurations with mountain_sim.py and print the comparison as Markdown.

usage: mountain_eval.py ORIGINAL.nbt V2.nbt      (about 5 minutes on 24 threads)
"""
import math, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mountain_sim import *
from multiprocessing import Pool

def noise_hills(seed, grade):
    c = {}
    def n(ix, iz, q, k):
        fx, fz = ix / q, iz / q; a, b = math.floor(fx), math.floor(fz); u, v = fx - a, fz - b
        g = lambda i, j: random.Random((seed * 1000003 + k * 7919) ^ (i * 73856093) ^ (j * 19349663)).random()
        return (g(a, b) * (1-u) + g(a+1, b) * u) * (1-v) + (g(a, b+1) * (1-u) + g(a+1, b+1) * u) * v
    def h(x, z):
        if -x < 8: return 0
        if (x, z) not in c: c[x, z] = round((5 * n(x, z, 11, 1) + 1.2 * n(x, z, 3, 2) - 1.5) * min(1, (-x - 8) / 8) + grade * (-x - 8))
        return c[x, z]
    return h
def grade_up(deg, rise=12):
    t = math.tan(math.radians(deg)); return lambda x, z: 0 if -x < 9 else min(rise, math.floor((-x - 9) * t + 1e-9) + 1)
def cross_slope(deg):
    t = math.tan(math.radians(deg))
    return lambda x, z: math.floor((z - 5) * t * min(1, max(0, (-x - 6) / 16)) + .5)

def job(a):
    kind, fn, o, arg = a; t = Tank(load(fn), **o); st = ground(t)[0]; st.hull = 0
    if kind == 'static':
        w = t.wheels; st, comp, clear = ground(t); y0 = st.x[1] - t.com[1]
        fx = min(q.at[0] for q in w); rx = max(q.at[0] for q in w); half = max(q.at[2] for q in w) - t.com[2]
        P = [(p[0] + t.com[0], p[1] + t.com[1] + y0) for p in t.pts]
        ap = min(math.degrees(math.atan2(y, fx - x)) for x, y in P if x < fx - .01)
        de = min(math.degrees(math.atan2(y, x - rx)) for x, y in P if x > rx + .01)
        br = min(math.degrees(math.atan2(y, x - fx) + math.atan2(y, rx - x)) for x, y in P if fx + .3 < x < rx - .3)
        wy = w[0].at[1]; L = [0, 0, 0]
        load_ = [q.k * st.travel[i] for i, q in enumerate(w)]; tot = sum(load_)
        F = len(w) * t.rpm * 1.75 * w[0].drive; W = t.m * G
        return dict(mass=t.m, com=t.com, comh=t.com[1] + y0, clear=clear, comp=[st.travel[i] for i in range(len(w))], load=[round(100 * l / tot) for l in load_], tot=tot,
                    approach=ap, departure=de, breakover=br, tipside=math.degrees(math.atan2(half, t.com[1] - wy)), tipback=math.degrees(math.atan2(rx - t.com[0], t.com[1] - wy)),
                    F=F, W=W, ramp=math.degrees(math.asin(min(1, F / W))), top=t.rpm * 1.75 * w[0].drive / (.075 * w[0].fr), y0=y0, wheel=wy + y0, maxload=sum(.65 * q.k for q in w) / W)
    ok = lambda D: (lambda s: -s.x[0] > D)
    if kind == 'climb':
        D = 9 + 12 / math.tan(math.radians(arg)) + 9
        return sim(t, grade_up(arg), D / 3 * 3 + 10, st, stop=ok(D)) == 'ok'
    if kind == 'step': return all(sim(t, lambda x, z: 0 if -x < 9 else arg, 22, s, stop=ok(17), target=v) == 'ok' for v in (2, 3, 4) for s in [ground(t)[0]])
    if kind == 'ditch': return sim(t, lambda x, z: -4 if 9 <= -x < 9 + arg else 0, 24, st, stop=ok(22)) == 'ok'
    if kind == 'side':
        m = [0]
        def lg(s): m[0] = max(m[0], abs(s.ang()[1]))
        r = sim(t, cross_slope(arg), 50, st, stop=ok(45), log=lg); return r == 'ok', m[0]
    if kind == 'rough': return sim(t, noise_hills(200 + arg[0], arg[1]), 42 / arg[2] * 2 + 8, st, stop=ok(42), target=arg[2])
    flat = lambda x, z: 0
    if kind == 'brake':
        sim(t, flat, 8, st, throttle=1 if arg > 90 else None, target=arg); v = math.hypot(st.v[0], st.v[2]); x = st.x[0]
        sim(t, flat, 30, st, target=0, stop=lambda s: abs(s.v[0]) < .05); return v, x - st.x[0], st.t
    if kind == 'hold':                                   # park with full brakes in the middle of a hill, 10 s
        h = lambda x, z: math.floor((-x) * math.tan(math.radians(arg)) + 1e-9); y = st.x[1]
        s = State(t, y + 1.5, pitch=math.radians(arg)); sim(t, h, 3, s, target=0); x = s.x[0]; r = sim(t, h, 10, s, target=0); return r, s.x[0] - x
    if kind == 'turn':
        sim(t, flat, 4, st, target=arg, turn=1); p = []; m = [0]
        def lg(s): p.append((s.x[0], s.x[2])); m[0] = max(m[0], abs(s.ang()[1]))
        sim(t, flat, 14, st, target=arg, turn=1, log=lg)
        d = [math.dist(a, b) for a in p[::20] for b in p[::20]]; return max(d) / 2, m[0]
    if kind == 'pivot':
        sim(t, flat, 3, st, throttle=arg, pivot=1); a = st.ang()[2]; x = st.x[:]
        sim(t, flat, .5, st, throttle=arg, pivot=1); return abs((st.ang()[2] - a + 180) % 360 - 180) / .5, math.dist(x, st.x)

CLIMB, SIDE = (10, 15, 20, 25, 30, 35, 40, 45), (10, 15, 20, 25, 30, 35, 40, 45)
ROUGH = [(i, g, v) for i in range(14) for g in (0, .2, .33) for v in (2, 3, 4)]
TASKS = [('static', 0)] + [('climb', d) for d in CLIMB] + [('side', d) for d in SIDE] + [('step', n) for n in (1, 2, 3)] + [('ditch', n) for n in (1, 2, 3, 4)] \
    + [('rough', r) for r in ROUGH] + [('brake', 4), ('brake', 99), ('hold', 27), ('hold', 45), ('turn', 2), ('turn', 4), ('pivot', .4)]

def measure(cfgs):
    js = [(k, f, o, a) for _, f, o in cfgs for k, a in TASKS]
    with Pool() as p: rs = p.map(job, js, 1)
    out = {}
    for i, c in enumerate(cfgs): out[c[0]] = {t: r for t, r in zip(TASKS, rs[i * len(TASKS):(i + 1) * len(TASKS)])}
    return out

def upto(r, kind, seq, f=lambda v: v):
    best = 0
    for n in seq:
        if not f(r[(kind, n)]): break
        best = n
    return best

def rows(r, rpm, n=6):
    s = r[('static', 0)]; c = s['comp']; su = 16 * n * rpm; cap = 1536 * rpm
    b4, bt = r[('brake', 4)], r[('brake', 99)]; h1, h2 = r[('hold', 27)], r[('hold', 45)]
    ro = lambda g: '%d / %d' % (sum(r[('rough', q)] == 'ok' for q in ROUGH if q[1] == g), len(ROUGH) // 3)
    hold = lambda h: 'rolls over' if h[0] == 'rolled over' else '%.1f blocks' % abs(h[1])
    top = upto(r, 'climb', CLIMB); sd = upto(r, 'side', SIDE, lambda v: v[0])
    return [
        ('Ground clearance, lowest hull point', '%.2f' % s['clear']), ('Mass', '%.0f' % s['mass']), ('Centre of gravity above ground', '%.2f' % s['comh']),
        ('Suspension compression, parked', '%.3f to %.3f' % (min(c), max(c))), ('Load the springs can carry / weight', '%.1f x' % s['maxload']),
        ('Load on front / middle / rear axle, %', ' / '.join(str(s['load'][i] + s['load'][i + 1]) for i in range(0, n, 2))),
        ('Engine pull / weight', '%.2f' % (s['F'] / s['W'])), ('Steepest smooth ramp, by pull', '%.0f°' % s['ramp'] if s['F'] < s['W'] else 'not limited by pull'),
        ('Steepest block hill climbed, 12 high', '%d°' % top if top else 'none'), ('Highest single step', '%d' % upto(r, 'step', (1, 2, 3))), ('Widest ditch crossed', '%d' % upto(r, 'ditch', (1, 2, 3, 4))),
        ('Steepest side slope driven along', '%d°' % sd if sd else 'none'), ('Approach / departure / breakover angle', '%.0f° / %.0f° / %.0f°' % (s['approach'], s['departure'], s['breakover'])),
        ('Rollover angle sideways / backward', '%.0f° / %.0f°' % (min(60, s['tipside']), min(60, s['tipback']))),
        ('Random hills finished: level, +11°, +18°', ', '.join(ro(g) for g in (0, .2, .33))),
        ('Top speed, blocks/s', '%.1f' % s['top']), ('Stopping distance from 4 blocks/s', '%.2f' % b4[1]), ('Stopping distance from top speed', '%.2f' % bt[1]),
        ('Roll-back in 10 s, full brake, 27° hill', hold(h1)), ('Roll-back in 10 s, full brake, 45° hill', hold(h2)),
        ('Turning radius at 2 / 4 blocks/s', '%.1f / %.1f' % (r[('turn', 2)][0], r[('turn', 4)][0])),
        ('Engine stress used / available, SU', '{:,} / {:,} ({:.0%})'.format(su, cap, su / cap)), ('Diesel, mB per tick', '0.10')]

if __name__ == '__main__':
    O, V = sys.argv[1:3]
    cf = [('Original 64 RPM / 10', O, {}, 64), ('Original hull 128 / 20', O, dict(rpm=128, S=20), 128), ('Original hull 192 / 30', O, dict(rpm=192, S=30), 192),
          ('v2 hull 128 / 20', V, dict(rpm=128, S=20, spring=1, drive=1, height=0), 128), ('v2 hull 192 / 30', V, dict(rpm=192, S=30, spring=1, drive=1, height=0), 192), ('**v2 recommended**', V, {}, 128)]
    r = measure([c[:3] for c in cf]); t = [rows(r[c[0]], c[3]) for c in cf]
    print('| | ' + ' | '.join(c[0] for c in cf) + ' |\n|' + '---|' * (len(cf) + 1))
    for i in range(len(t[0])): print('| ' + t[0][i][0] + ' | ' + ' | '.join(q[i][1] for q in t) + ' |')
    print(); print(r[cf[-1][0]][('static', 0)]); print({k: v for k, v in r[cf[-1][0]].items() if k[0] not in ('static', 'rough')})
