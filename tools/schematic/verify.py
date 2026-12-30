#!/usr/bin/env python3
"""Compare original and converted schematics; write bill of materials. verify.py ORIG NEW BOM.md PREVIEW.png"""
import collections, copy, os, struct, sys, zlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nbt, camo_convert as C
def read(fn):
    _, r = nbt.load(fn); d = nbt.simp(10, r)
    return d, {tuple(b['pos']): (d['palette'][b['state']]['Name'], d['palette'][b['state']].get('Properties'), b.get('nbt')) for b in d['blocks']}
def norm(v):
    if isinstance(v, dict): return {k: norm(x) for k, x in v.items()}
    if isinstance(v, list): return [norm(x) for x in v]
    return 'STEEL' if C.steel(v) else v
def skin(n, be):
    if C.steel(n): return n
    hits = []
    def go(v):
        if isinstance(v, dict):
            for k, x in v.items():
                if k in ('Material', 'material') and isinstance(x, dict) and C.steel(x.get('Name')): hits.append(x['Name'])
                else: go(x)
    go(be or {}); return hits[0] if hits else None
def main(a, b, bom, png):
    A, X = read(a); B, Y = read(b); bad = []; swapped = recol = 0
    if set(X) != set(Y): bad.append('block positions differ')
    for k in set(A) | set(B):
        if k not in ('palette', 'blocks') and A.get(k) != B.get(k): bad.append('root tag changed: ' + k)
    for p, (n, pr, be) in X.items():
        m, qr, ce = Y[p]
        if n in C.ARMOR:
            swapped += 1
            if not C.steel(m) or qr or ce: bad.append(f'{p} bad armor {m}')
        elif C.steel(n):
            recol += n != m
            if not C.steel(m) or qr != pr or ce != be: bad.append(f'{p} bad steel')
        else:
            if m != n or qr != pr or norm(ce) != norm(be): bad.append(f'{p} changed {n} -> {m}')
            recol += ce != be
            sk = skin(m, ce)
            if sk and str(ce).count("'rha:") != str(ce).count(sk + "'"): bad.append(f'{p} skin and item differ')
    if any(v[0].startswith('securitycraft') for v in Y.values()): bad.append('SecurityCraft remains')
    if len(B['palette']) != len({str(q) for q in B['palette']}): bad.append('duplicate palette entries')
    cubes = collections.Counter(v[0] for v in Y.values() if C.steel(v[0]))
    skins = collections.Counter(s for n, _, be in Y.values() if not C.steel(n) for s in [skin(n, be)] if s)
    tot = cubes + skins
    parts = collections.Counter(v[0] for v in Y.values() if not C.steel(v[0]))
    tires = sum('large_tire' in str(v[2]) for v in Y.values())
    print('blocks', len(Y), 'armor swapped', swapped, 'steel recoloured', recol, 'problems', bad or 'none')
    if bom:
        title = {C.G: '4BO green', C.O: 'Olive', C.B: 'Kat brown', C.D: 'Jet dark gray', C.K: 'Charcoal black'}
        with open(bom, 'w', encoding='utf8', newline='\n') as f:
            f.write('| Camo colour | Block ID | Cubes | Copycat skins | Total | Steel blocks to cut |\n|---|---|---|---|---|---|\n'); need = 0
            for k in sorted(tot, key=lambda k: -tot[k]):
                s = -(-tot[k] // 4); need += s
                f.write(f'| {title[k]} | `{k}` | {cubes[k]} | {skins[k]} | {tot[k]} | {s} |\n')
            f.write(f'| **Total** | | **{sum(cubes.values())}** | **{sum(skins.values())}** | **{sum(tot.values())}** | **{need}** ({need*9} steel ingots) |\n\n')
            f.write('| Other block | Count |\n|---|---|\n')
            for k, v in sorted(parts.items(), key=lambda t: (-t[1], t[0])): f.write(f'| `{k}` | {v} |\n')
            f.write(f'| `offroad:large_tire` (in wheel mounts) | {tires} |\n')
    if png: preview(Y, B['size'], png)
    return bad
def preview(Y, size, png):
    s = 16; sx, sy, sz = size
    def col(p):
        n, _, be = Y[p]; k = skin(n, be); c = C.RGB.get(k)
        if c is None:
            if n == 'copycats:copycat_slab' or 'cable' in n: return (120, 100, 70)
            c = (90, 90, 95) if ('cannon' in n or 'cbc' in n) else (55, 55, 60) if 'wheel' in n else (120, 100, 70)
        return c
    views = [('top', sx, sz, lambda u, v: [(u, y, v) for y in range(sy - 1, -1, -1)]),
             ('right (north)', sx, sy, lambda u, v: [(u, sy - 1 - v, z) for z in range(sz)]),
             ('left (south)', sx, sy, lambda u, v: [(u, sy - 1 - v, z) for z in range(sz - 1, -1, -1)]),
             ('front', sz, sy, lambda u, v: [(x, sy - 1 - v, u) for x in range(sx)]),
             ('rear', sz, sy, lambda u, v: [(x, sy - 1 - v, u) for x in range(sx - 1, -1, -1)])]
    W = s * (sx + sz + 3); H = s * (sz + 2 * sy + 4); img = [[(214, 219, 224)] * W for _ in range(H)]
    at = [(1, 1), (1, sz + 2), (1, sz + sy + 3), (sx + 2, sz + 2), (sx + 2, sz + sy + 3)]
    for (nm, w, h, ray), (ox, oy) in zip(views, at):
        for u in range(w):
            for v in range(h):
                hit = next(((i, p) for i, p in enumerate(ray(u, v)) if p in Y), None)
                if not hit: continue
                f = max(.62, 1.12 - .05 * hit[0]); c = tuple(min(255, int(q * f * 1.25)) for q in col(hit[1]))
                for a in range(s):
                    for b in range(s):
                        e = tuple(int(q * .82) for q in c) if a == 0 or b == 0 else c
                        img[(oy + v) * s + b][(ox + u) * s + a] = e
    raw = b''.join(b'\0' + bytes(q for p in r for q in p) for r in img)
    ch = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    open(png, 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', W, H, 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(raw, 9)) + ch(b'IEND', b''))
if __name__ == '__main__': sys.exit(1 if main(*(sys.argv[1:] + [None, None])[:4]) else 0)
