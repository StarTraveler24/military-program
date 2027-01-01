#!/usr/bin/env python3
"""Rigid-body simulation of a tank schematic on Offroad wheel mounts.

The wheel part is a line-by-line port of WheelMountBlockEntity.sable$physicsTick and
computeMaxExtensionToTerrain (create-aeronautics 1.3.3) with the Suspension Wrench 1.0.1
offsets and multipliers. Everything else is an APPROXIMATION of Sable/Rapier:
  * hull contact is solved on sample points of the hull, with friction 1.0
  * block masses come from the mods' physics_block_properties, 1.0 where none is given
  * terrain is a height field of full blocks
It is a comparison tool. It is not a substitute for a test drive in the game.

Body axes are schematic axes: front is -x, up is +y, north side is low z.
"""
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nbt

G, DT = 11.0, 1 / 40                     # Sable gravity; 2 physics substeps per game tick
TIRE = {'offroad:small_tire': .75, 'offroad:tire': .96875, 'offroad:large_tire': 1.25, 'offroad:monstrous_tire': 2.0}
IGNORE = ('minecraft:air',)

def load(fn):
    _, r = nbt.load(fn); d = nbt.simp(10, r)
    return {tuple(b['pos']): (d['palette'][b['state']]['Name'], d['palette'][b['state']].get('Properties') or {}, b.get('nbt') or {})
            for b in d['blocks'] if d['palette'][b['state']]['Name'] not in IGNORE}

def mass(name, p):
    if 'copycat' not in name: return 1.0
    n = int(p.get('layers', 0))
    if n: return .25 if n < 3 else .5 if n < 5 else .75 if n < 7 else 1.0
    return .25 if 'ladder' in name or 'panel' in name else .5 if 'slope' in name or 'slab' in name else 1.0

def shape(name, p):
    """Sample points (0..1 in the cell) of the collision shape."""
    s = (0, .5, 1); f = p.get('facing', '')
    along = {'east': lambda x, z: x, 'west': lambda x, z: 1 - x, 'south': lambda x, z: z, 'north': lambda x, z: 1 - z}
    if 'slope' in name and p.get('half') in ('top', 'bottom'):
        t = along[f]
        if p['half'] == 'top': return [(x, 1 - t(x, z), z) for x in s for z in s] + [(x, 1, z) for x in (0, 1) for z in (0, 1)]
        return [(x, t(x, z), z) for x in s for z in s] + [(x, 0, z) for x in s for z in s]
    lo, hi = [0, 0, 0], [1, 1, 1]
    if 'layer' in name or 'panel' in name or 'ladder' in name or 'nameplate' in name:
        w = int(p.get('layers', 1)) / 8 if 'layer' in name else .1875
        a, sg = {'east': (0, 1), 'west': (0, -1), 'south': (2, 1), 'north': (2, -1), 'up': (1, 1), 'down': (1, -1)}[f]
        if sg > 0: hi[a] = w
        else: lo[a] = 1 - w
    elif name.endswith('slab') and p.get('type') in ('bottom', 'top'):
        if p['type'] == 'bottom': hi[1] = .5
        else: lo[1] = .5
    g = [[lo[i], (lo[i] + hi[i]) / 2, hi[i]] for i in range(3)]
    return [(x, y, z) for x in g[0] for y in g[1] for z in g[2] if (y == lo[1] or x in (lo[0], hi[0]) or z in (lo[2], hi[2]))]

class Wheel: pass

class Tank:
    def __init__(self, cells, **over):
        """over: tire radius r, S, rpm, height, spring, drive, grip, lat {x: offset along x}, out (outward offset)"""
        self.m = sum(mass(n, p) for n, p, _ in cells.values())
        c = [0, 0, 0]
        for pos, (n, p, _) in cells.items():
            for i in range(3): c[i] += mass(n, p) * (pos[i] + .5) / self.m
        self.com = c; I = [[0] * 3 for _ in range(3)]
        for pos, (n, p, _) in cells.items():
            w = mass(n, p); d = [pos[i] + .5 - c[i] for i in range(3)]; q = sum(t * t for t in d)
            for i in range(3):
                for j in range(3): I[i][j] += w * ((q + 1 / 6 if i == j else 0) - d[i] * d[j])
        self.Ii = inv(I); self.cells = cells
        pts = set()
        for pos, (n, p, _) in cells.items():
            below = (pos[0], pos[1] - 1, pos[2]) in cells
            side = any((pos[0] + a, pos[1], pos[2] + b) not in cells for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            if pos[1] > 3 or 'wheel_mount' in n or (below and not side): continue
            pts.update(tuple(pos[i] + q[i] for i in range(3)) for q in shape(n, p))
        # only points that are lowest in their x,z column or on the outside matter
        low = {}
        for p in pts: low[(p[0], p[2])] = min(low.get((p[0], p[2]), 99), p[1])
        self.pts = [[p[i] - c[i] for i in range(3)] for p in pts if p[1] - low[(p[0], p[2])] <= 1.01]
        self.wheels = []
        eng = [b for n, _, b in cells.values() if 'medium_engine' in n]
        self.rpm = over.get('rpm', eng[0]['ScrollValue'] if eng else 64)
        for pos, (n, p, b) in sorted(cells.items()):
            if n != 'offroad:wheel_mount': continue
            s = -1 if p['facing'] == 'north' else 1
            lat, out = b['SW_LateralOffset'] * -s, over.get('out', b['SW_LongitudinalOffset'])
            if 'lat' in over: lat = over['lat'].get(pos[0], 0)
            h = over.get('height', b['SW_HeightOffset'])
            at = (pos[0] + .5 + lat, pos[1] + .5 + h, pos[2] + .5 + s * (1 + out))
            w = Wheel()
            w.p = [at[i] - c[i] for i in range(3)]; w.at = at
            w.r = over.get('r', TIRE[b['CurrentStack']['id']]); w.S = over.get('S', b['ScrollValue'])
            w.spring = over.get('spring', b['SW_SpringMultiplier']); w.drive = over.get('drive', b['SW_DriveMultiplier']); w.grip = over.get('grip', b['SW_GripMultiplier'])
            k = cross(w.p, (0, 1, 0)); w.meff = 1 / (1 / self.m + dot(k, mv(self.Ii, k)))
            e = min(w.meff / w.S, 1) * 10 * w.S
            w.k, w.c, w.fr = e * 40 * w.spring, e, 2 * e
            w.mf, w.mr = -(pos[0] + .5), -(pos[2] + .5)
            self.wheels.append(w)
        for a in ('mf', 'mr'):                           # what the software sees: mount blocks around their centre
            q = sum(getattr(w, a) for w in self.wheels) / len(self.wheels)
            for w in self.wheels: setattr(w, a, getattr(w, a) - q)
        self.R = max(w.mf for w in self.wheels) / math.tan(math.radians(30))      # driving.lua turnRadius
        self.fmax = max(abs(w.p[0]) for w in self.wheels)
    def settle(self):
        """Parked on level ground: compression of each wheel and height of the body origin."""
        y = 3.0
        st = State(self, y); sim(self, lambda x, z: 0, 6, st, target=0)
        return st

def cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
def dot(a, b): return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
def mv(M, v): return (dot(M[0], v), dot(M[1], v), dot(M[2], v))
def inv(a):
    (A,B,C),(D,E,F),(g,H,I) = a; d = A*(E*I-F*H)-B*(D*I-F*g)+C*(D*H-E*g)
    return [[(E*I-F*H)/d,(C*H-B*I)/d,(B*F-C*E)/d],[(F*g-D*I)/d,(A*I-C*g)/d,(C*D-A*F)/d],[(D*H-E*g)/d,(B*g-A*H)/d,(A*E-B*D)/d]]

class State:
    def __init__(self, tank, y, pitch=0, roll=0, x=0, z=None):
        self.x = [x, y, tank.com[2] if z is None else z]; self.v = [0, 0, 0]; self.w = [0, 0, 0]
        cp, sp, cr, sr = math.cos(pitch), math.sin(pitch), math.cos(roll), math.sin(roll)
        # pitch > 0 lifts the nose (-x); roll > 0 lifts the south side
        Z = [[cp, sp, 0], [-sp, cp, 0], [0, 0, 1]]; X = [[1, 0, 0], [0, cr, sr], [0, -sr, cr]]
        self.R = [[sum(Z[i][k] * X[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
        self.travel = {}; self.hull = 0
    def ang(self):
        R = self.R; return math.degrees(math.asin(max(-1, min(1, -R[1][0])))), math.degrees(math.asin(max(-1, min(1, R[1][2])))), math.degrees(math.atan2(R[2][0], R[0][0]))
    def up(self): return math.degrees(math.acos(max(-1, min(1, self.R[1][1]))))

def cast(h, o, d):
    """Ray from o along d (length 5) through the block height field: (distance, normal) or None."""
    ix, iz = math.floor(o[0]), math.floor(o[2])
    if o[1] < h(ix, iz): return None                     # starts inside a block: distance 0, skipped by the mod
    t = 0; n = None
    while True:
        H = h(ix, iz)
        tx = ((ix + (d[0] > 0)) - o[0]) / d[0] if abs(d[0]) > 1e-9 else 9e9
        tz = ((iz + (d[2] > 0)) - o[2]) / d[2] if abs(d[2]) > 1e-9 else 9e9
        te = min(tx, tz)
        if d[1] < -1e-9:
            tt = (H - o[1]) / d[1]
            if t <= tt <= te: return (tt, (0, 1, 0)) if tt <= 5 else None
        if te > 5: return None
        t = te
        if tx < tz: ix += 1 if d[0] > 0 else -1; n = (-1 if d[0] > 0 else 1, 0, 0)
        else: iz += 1 if d[2] > 0 else -1; n = (0, 0, -1 if d[2] > 0 else 1)
        if o[1] + d[1] * t < h(ix, iz): return t, n

def sim(tk, h, seconds, st, target=3.0, steer=True, stop=None, log=None, brake=None, throttle=None, mu=1.0, hullmu=1.0, turn=None, pivot=0):
    """turn: -1..1 steers every axle the way driving.lua does; pivot: 1 drives the two sides in opposite directions"""
    R = st.R; m = tk.m; z0 = st.x[2]
    for step in range(int(seconds / DT)):
        R = st.R; x, v, w = st.x, st.v, st.w
        pitch, roll, yaw = st.ang()
        fwd = -(v[0] * R[0][0] + v[1] * R[1][0] + v[2] * R[2][0])
        w0 = tk.wheels[0]; full = tk.rpm * 1.75 * w0.drive
        if throttle is not None: b = 1 - throttle
        elif brake is not None: b = brake
        elif target <= 0: b = 1.0
        else:                                            # what the computer does: hold a speed with partial brake
            dr = lambda q: full * (1 - q) - target * (.075 + .3 * q) * w0.fr
            b = max(0, min(1, dr(0) / (full + .3 * w0.fr * target))) + .35 * (fwd - target)
            b = round(max(0, min(1, b)) * 15) / 15
        sgn = max(-1, min(1, ((x[2] - z0) * .15 - math.radians(yaw) * 2.0))) if steer else 0
        imp = [0, -G * m * DT, 0]; tq = [0, 0, 0]
        for i, wh in enumerate(tk.wheels):
            a = sgn * math.radians(30) * (-wh.p[0]) / tk.fmax
            if turn is not None: a = max(-math.pi / 6, min(math.pi / 6, math.atan(wh.mf / (tk.R / turn - wh.mr)))) if turn else 0
            F = full * (1 if not pivot or (wh.mr < 0) == (pivot > 0) else -1)
            fa = (math.cos(a), 0, math.sin(a)); ax = (-math.sin(a), 0, math.cos(a))     # wheel "forward" (+x) and axle
            arm = mv(R, wh.p); best = None
            d = (-R[0][1], -R[1][1], -R[2][1]); dist, nrm = 5.0, (0, 1, 0)
            for k in (-1, 0, 1):
                o = mv(R, (wh.p[0] + fa[0] * k, wh.p[1], wh.p[2] + fa[2] * k)); o = (o[0] + x[0], o[1] + x[1], o[2] + x[2])
                q = cast(h, o, d)
                if not q or q[0] < .05: continue
                if R[0][1] * q[1][0] + R[1][1] * q[1][1] + R[2][1] * q[1][2] < .5: continue
                if q[0] <= dist: dist, nrm = q
            if dist > .65 + wh.r + .25: st.travel[i] = None; continue
            tr = max(0, min(.65, .10833333 + dist - wh.r)); st.travel[i] = .65 - tr
            vp = [v[j] + cross(w, arm)[j] for j in range(3)]
            vl = [R[0][j] * vp[0] + R[1][j] * vp[1] + R[2][j] * vp[2] for j in range(3)]
            N = ((.65 - tr) * wh.k - vl[1] * wh.c) * DT
            f = (-dot(vl, fa) * (.075 + .3 * b) * min(mu, 1) * wh.fr - F * (1 - b) * min(mu, 1)) * DT
            g = -.6 * wh.grip * mu * dot(vl, ax) * wh.fr * DT
            L = mv(R, [f * fa[j] + g * ax[j] for j in range(3)])
            J = [L[j] + N * nrm[j] for j in range(3)]; T = cross(arm, J)
            for j in range(3): imp[j] += J[j]; tq[j] += T[j]
        v = [v[j] + imp[j] / m for j in range(3)]
        Rt = list(zip(*R)); iw = lambda t: mv(R, mv(tk.Ii, mv(Rt, t)))
        dw = iw(tq); w = [w[j] + dw[j] for j in range(3)]
        con = []
        for p in tk.pts:
            r = mv(R, p); q = (r[0] + x[0], r[1] + x[1], r[2] + x[2]); ix, iz = math.floor(q[0]), math.floor(q[2])
            dep = h(ix, iz) - q[1]
            if dep <= 0: continue
            n = (0, 1, 0); fx, fz = q[0] - ix, q[2] - iz
            for dd, a, c in ((fx, -1, 0), (1 - fx, 1, 0), (fz, 0, -1), (1 - fz, 0, 1)):
                if dd < dep and h(ix + a, iz + c) <= q[1]: dep, n = dd, (a, 0, c)
            k = cross(r, n); con.append([r, n, 1 / (1 / m + dot(k, iw(k))), max(0, dep - .01) * .2 / DT, 0.0])
        if con:
            st.hull += 1
            for _ in range(8):
                for c in con:
                    r, n, me, bias, acc = c; cv = cross(w, r); u = [v[j] + cv[j] for j in range(3)]; vn = dot(u, n)
                    j = max(0, acc + (bias - vn) * me) - acc; c[4] += j
                    t = [u[i] - vn * n[i] for i in range(3)]; s = math.sqrt(dot(t, t)); J = [j * n[i] for i in range(3)]
                    if s > 1e-6:
                        q = min(hullmu * max(j, 0) , s * me * .5) / s
                        J = [J[i] - q * t[i] for i in range(3)]
                    v = [v[i] + J[i] / m for i in range(3)]; dd = iw(cross(r, J)); w = [w[i] + dd[i] for i in range(3)]
        st.v, st.w = v, w; st.x = [x[j] + v[j] * DT for j in range(3)]
        a = math.sqrt(dot(w, w)) * DT
        if a > 1e-9:
            u = [q * DT / a for q in w]; c, s = math.cos(a), math.sin(a)
            K = [[c + u[0]*u[0]*(1-c), u[0]*u[1]*(1-c) - u[2]*s, u[0]*u[2]*(1-c) + u[1]*s],
                 [u[1]*u[0]*(1-c) + u[2]*s, c + u[1]*u[1]*(1-c), u[1]*u[2]*(1-c) - u[0]*s],
                 [u[2]*u[0]*(1-c) - u[1]*s, u[2]*u[1]*(1-c) + u[0]*s, c + u[2]*u[2]*(1-c)]]
            st.R = [[sum(K[i][k] * R[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
        st.t = (step + 1) * DT
        if log: log(st)
        if st.up() > 80: return 'rolled over'
        if stop and stop(st): return 'ok'
    return 'timeout'

def ground(tk):
    """Settled ride: body height, pitch, mean compression, lowest hull point above ground."""
    st = tk.settle(); pts = [st.x[1] + mv(st.R, p)[1] for p in tk.pts]
    return st, sum(t or 0 for t in st.travel.values()) / len(tk.wheels), min(pts)
