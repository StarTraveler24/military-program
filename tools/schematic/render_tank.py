#!/usr/bin/env python3
"""Ray-traced preview images of the tank schematics (needs only the standard library).

usage: render_tank.py ORIGINAL.nbt V2.nbt OUTPUT_FOLDER
Shapes are simplified; colours are the camouflage colours, not the game textures.
"""
import math, os, struct, sys, zlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import camo_convert as C
from mountain_sim import *
from multiprocessing import Pool

def colour(n, be):
    m = (be.get('Material') or {}).get('Name') or ((be.get('material_data') or {}).get('bottom') or {}).get('material', {}).get('Name')
    k = n if n.startswith('rha:') else m
    if k in C.RGB: return tuple(min(255, int(v * 1.35)) for v in C.RGB[k])
    if k == 'minecraft:sea_lantern': return (225, 240, 235)
    for a, c in (('optical', (205, 165, 85)), ('navigation', (220, 180, 70)), ('modem', (215, 212, 200)), ('cable', (70, 70, 74)), ('nameplate', (24, 24, 26)), ('cannon', (96, 98, 104)), ('cbc', (78, 80, 86)),
                 ('assembler', (200, 160, 80)), ('wheel', (60, 60, 64)), ('chest', (150, 105, 50)), ('engine', (120, 60, 50)), ('computer', (190, 165, 70))):
        if a in n: return c
    return (140, 110, 72)

def box(n, p):
    """(low corner, high corner, slope) where slope = (axis, sign, half)"""
    f = p.get('facing', ''); ax = {'east': (0, 1), 'west': (0, -1), 'south': (2, 1), 'north': (2, -1)}.get(f, (1, 1)); lo, hi = [0, 0, 0], [1, 1, 1]
    if 'slope' in n and p.get('half'): return lo, hi, (*ax, p['half'])
    if 'layer' in n or 'panel' in n or 'ladder' in n or 'nameplate' in n:
        w = int(p.get('layers', 1)) / 8 if 'layer' in n else .1875
        if ax[1] > 0: hi[ax[0]] = w
        else: lo[ax[0]] = 1 - w
    elif n.endswith('slab'): hi[1] = .5
    elif n.endswith(':cable') or 'barrel' in n or 'silencer' in n: lo, hi = [.3, .3, .3] , [.7, .7, .7]; 
    if 'barrel' in n or 'silencer' in n: lo[0], hi[0] = 0, 1
    return lo, hi, None

def level(x, z): return 0
def hill(x, z): return 0 if -x < 9 or not -1 <= z < 12 else min(8, (-x - 9) // 2 + 1)

class Scene:
    def __init__(s, fn, pose=None, terrain=None, **over):
        s.t = Tank(load(fn), **over); st = pose or ground(s.t)[0]; s.R, s.x, s.h = st.R, st.x, terrain or level
        s.cells = {p: (colour(n, b), *box(n, q)) for p, (n, q, b) in s.t.cells.items()}
        tr = st.travel; s.w = []
        for i, w in enumerate(s.t.wheels):
            drop = (.65 - .10833 - tr[i]) if tr.get(i) is not None else .65 - .10833
            s.w.append((w.at[0], w.at[1] - drop, w.at[2], w.r))
    def hit(s, o, d):
        """Nearest surface along world ray o + t d: (t, colour, normal)."""
        best = (1e9, None, None); Rt = list(zip(*s.R)); q = [o[i] - s.x[i] for i in range(3)]
        O = [v + s.t.com[i] for i, v in enumerate(mv(Rt, q))]; D = mv(Rt, d)
        for cx, cy, cz, r in s.w:                                # tires: cylinders along z
            a = D[0]**2 + D[1]**2; ex, ey = O[0] - cx, O[1] - cy; b = ex * D[0] + ey * D[1]; c = ex*ex + ey*ey - r*r; q = b*b - a*c
            if q > 0:
                t = (-b - math.sqrt(q)) / a; z = O[2] + D[2] * t
                if 0 < t < best[0] and abs(z - cz) < .44:
                    px, py = ex + D[0] * t, ey + D[1] * t; tread = int(math.atan2(py, px) * 14) % 2
                    best = (t, (46, 46, 48) if tread else (30, 30, 32), mv(s.R, (px / r, py / r, 0)))
            if abs(D[2]) > 1e-9:
                for sg in (-.44, .44):
                    t = (cz + sg - O[2]) / D[2]; u, v = ex + D[0] * t, ey + D[1] * t; g = math.hypot(u, v)
                    if 0 < t < best[0] and g < r:
                        best = (t, (36, 36, 38) if g > r * .5 else (120, 116, 104) if g > .28 else (70, 68, 62), mv(s.R, (0, 0, 1 if sg > 0 else -1)))
        t0, t1 = 0, 1e9; L = ((-1, 20), (-1, 10), (-1, 15))
        for i in range(3):
            if abs(D[i]) < 1e-9:
                if not L[i][0] < O[i] < L[i][1]: t1 = -1
                continue
            a, b = sorted(((L[i][0] - O[i]) / D[i], (L[i][1] - O[i]) / D[i])); t0, t1 = max(t0, a), min(t1, b)
        if t0 < t1:
            t = t0 + 1e-6; c = [math.floor(O[i] + D[i] * t) for i in range(3)]
            nx = [((c[i] + (D[i] > 0)) - O[i]) / D[i] if abs(D[i]) > 1e-9 else 1e9 for i in range(3)]; dt = [abs(1 / D[i]) if abs(D[i]) > 1e-9 else 1e9 for i in range(3)]
            while t < min(t1, best[0]):
                k = s.cells.get(tuple(c))
                if k:
                    r = s.inside(O, D, c, k)
                    if r and r[0] < best[0]: best = (r[0], r[2], mv(s.R, r[1])); break
                i = nx.index(min(nx)); t = nx[i]; nx[i] += dt[i]; c[i] += 1 if D[i] > 0 else -1
        g = s.land(o, d, best[0])
        return g or best
    def inside(s, O, D, c, k):
        col, lo, hi, sl = k; a, b, n = 0, 1e9, (0, 1, 0)
        for i in range(3):
            l, h = c[i] + lo[i], c[i] + hi[i]
            if abs(D[i]) < 1e-9:
                if not l <= O[i] <= h: return None
                continue
            u, v = (l - O[i]) / D[i], (h - O[i]) / D[i]; m = [0, 0, 0]; m[i] = -1 if D[i] > 0 else 1
            if u > v: u, v = v, u
            if u > a: a, n = u, tuple(m)
            b = min(b, v)
        if a >= b: return None
        if sl:                                                  # solid where y > 1 - along (top) or y < along (bottom)
            ax, sg, half = sl; f = lambda t: (lambda al, y: (y + al - 1) if half == 'top' else al - y)((O[ax] + D[ax] * t - c[ax]) if sg > 0 else 1 - (O[ax] + D[ax] * t - c[ax]), O[1] + D[1] * t - c[1])
            fa, fb = f(a + 1e-7), f(b - 1e-7)
            if fa < 0:
                if fb <= 0: return None
                a += (b - a) * fa / (fa - fb); m = [0, 0, 0]; m[ax] = -sg * .7071; m[1] = -.7071 if half == 'top' else .7071; n = tuple(m)
        e = [(O[i] + D[i] * a - c[i]) for i in range(3)]; rim = sum(v < .035 or v > .965 for v in e) > 1
        return a, n, tuple(int(v * .78) for v in col) if rim else col
    def land(s, o, d, far):
        if d[1] > .3: return None
        t = max(0, (26 - o[1]) / d[1]) if d[1] < 0 and o[1] > 26 else 0; c = [math.floor(o[0] + d[0] * (t + 1e-6)), math.floor(o[2] + d[2] * (t + 1e-6))]; n = None
        D = (d[0], d[2]); P = (o[0], o[2]); nx = [((c[i] + (D[i] > 0)) - P[i]) / D[i] if abs(D[i]) > 1e-9 else 1e9 for i in (0, 1)]; dt = [abs(1 / D[i]) if abs(D[i]) > 1e-9 else 1e9 for i in (0, 1)]
        while t < min(far, 150):
            H = s.h(c[0], c[1]); te = min(nx)
            if o[1] + d[1] * t < H - 1e-6 and n: q, m = t, n
            elif d[1] < 0 and t <= (H - o[1]) / d[1] <= te: q, m = (H - o[1]) / d[1], (0, 1, 0)
            else:
                i = nx.index(te); t = te; nx[i] += dt[i]; c[i] += 1 if D[i] > 0 else -1; n = ((-1 if D[0] > 0 else 1), 0, 0) if i == 0 else (0, 0, (-1 if D[1] > 0 else 1)); continue
            if q > far: return None
            v = ((c[0] * 73856093) ^ (c[1] * 19349663)) % 9 - 4; b = (104, 138, 74) if m[1] else (126, 98, 68)
            return q, tuple(x + v * 2 for x in b), m
        return None

SUN = (-.45, .78, -.43)
def shade(s, o, d):
    t, c, n = s.hit(o, d)
    if c is None: k = max(0, min(1, d[1] + .35)); return (206 - 40 * k, 222 - 26 * k, 236 - 8 * k)
    p = [o[i] + d[i] * t + n[i] * .01 for i in range(3)]; l = max(0, dot(n, SUN))
    if l > 0 and s.hit(p, SUN)[1] is not None: l = 0
    f = .50 + .12 * n[1] + .10 * abs(n[2]) + .62 * l; return tuple(min(255, v * f) for v in c)

def row(a):
    s, j, W, H, eye, look, size, fov = a; f = [look[i] - eye[i] for i in range(3)]; q = math.sqrt(dot(f, f)); f = [v / q for v in f]
    r = cross(f, (0, 1, 0)); q = math.sqrt(dot(r, r)); r = [v / q for v in r]; u = cross(r, f); out = []
    for i in range(W):
        px = [0, 0, 0]
        for a, b in ((.25, .25), (.75, .75)):
            x, y = (i + a) / W * 2 - 1, (1 - (j + b) / H * 2) * H / W
            if size: o = [eye[k] + r[k] * x * size + u[k] * y * size for k in range(3)]; d = f
            else: o = eye; d = [f[k] + (r[k] * x + u[k] * y) * fov for k in range(3)]; q = math.sqrt(dot(d, d)); d = [v / q for v in d]
            c = shade(s, o, d); px = [px[k] + c[k] / 2 for k in range(3)]
        out += [int(v) for v in px]
    return bytes(out)

def image(pool, s, W, H, eye, look, size=0, fov=.5): return pool.map(row, [(s, j, W, H, eye, look, size, fov) for j in range(H)], 4)
def png(fn, rows):
    W, H = len(rows[0]) // 3, len(rows); ch = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    open(fn, 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', W, H, 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(b''.join(b'\0' + r for r in rows), 9)) + ch(b'IEND', b''))

def climb(fn, h, until, seconds=14):
    t = Tank(load(fn)); s = ground(t)[0]; sim(t, h, seconds, s, stop=lambda s: -s.x[0] > until); return s

if __name__ == '__main__':
    O, V, out = sys.argv[1:4]; os.makedirs(out, exist_ok=True)
    with Pool() as p:
        v, o = Scene(V), Scene(O)
        png(out + '/mountain_tank_v2_front.png', image(p, v, 1200, 720, (-17, 9.5, -13), (-.8, 2.9, 5.3), fov=.47))
        png(out + '/mountain_tank_v2_rear_low.png', image(p, v, 1200, 720, (19, 2.0, -11), (.6, 2.9, 5.5), fov=.47))
        a = image(p, o, 700, 440, (-1, 3.6, -30), (-1, 3.6, 5), size=10.5); b = image(p, v, 700, 440, (-1, 3.6, -30), (-1, 3.6, 5), size=10.5)
        png(out + '/side_original_vs_v2.png', [x + b'\xff' * 30 + z for x, z in zip(a, b)])
        q = []
        for fn in (O, V):
            st = climb(fn, hill, 16.4); q.append(image(p, Scene(fn, st, hill), 700, 440, (-11, 5.5, -32), (-11, 5.5, 5), size=14))
        png(out + '/hill_original_vs_v2.png', [x + b'\xff' * 30 + z for x, z in zip(*q)])
