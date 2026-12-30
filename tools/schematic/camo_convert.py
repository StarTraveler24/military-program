#!/usr/bin/env python3
"""Convert SecurityCraft armor in a Create schematic to RHA hardened steel woodland camo.

usage: camo_convert.py ORIGINAL.nbt OUTPUT.nbt [--armor-only]

Only these things change:
  * securitycraft:reinforced_* cubes listed in ARMOR become rha:hardsteel* cubes
    (their SecurityCraft owner data is dropped; plain steel has no block entity)
  * the colour of existing rha hardsteel cubes and of hardsteel-skinned copycats
    (skipped with --armor-only). Copycat shape, facing and layers never change.
Any other SecurityCraft block stops the conversion so it can be reviewed by hand.
"""
import collections, copy, json, math, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nbt

ARMOR = {'securitycraft:reinforced_green_wool'}
G, O, B, D, K = ('rha:hardsteel_4bo', 'rha:hardsteelolive', 'rha:hardsteelkat',
                 'rha:hardsteeljet', 'rha:hardsteelcharcoal')
RGB = {G: (0x43,0x54,0x33), O: (0x52,0x5e,0x2d), B: (0x5d,0x3b,0x28),
       D: (0x38,0x38,0x38), K: (0x23,0x23,0x23)}
SHARE = [(K, .13), (D, .09), (B, .24), (O, .22)]   # remainder is 4BO green
SEED = 3100

def noise(seed, scale):
    rnd = {}
    def lattice(*p):
        if p not in rnd:
            rnd[p] = random.Random(hash((seed,) + p)).random()
        return rnd[p]
    def f(x, y, z):
        c = [x / scale[0], y / scale[1], z / scale[2]]
        i = [math.floor(v) for v in c]
        t = [(v - k) for v, k in zip(c, i)]
        t = [v * v * (3 - 2 * v) for v in t]
        s = 0
        for a in (0, 1):
            for b in (0, 1):
                for d in (0, 1):
                    w = (t[0] if a else 1 - t[0]) * (t[1] if b else 1 - t[1]) * (t[2] if d else 1 - t[2])
                    s += w * lattice(i[0] + a, i[1] + b, i[2] + d)
        return s
    return f

def paint(cells):
    """Assign colours by taking the highest cells of successive smooth noise fields."""
    out, free = {}, set(cells)
    for n, (col, share) in enumerate(SHARE):
        f = noise(SEED + n, (3.0, 2.3, 2.5))
        ranked = sorted(free, key=lambda p: (-f(*p), p))
        for p in ranked[:round(share * len(cells))]:
            out[p] = col; free.discard(p)
    for p in free: out[p] = G
    near = [(a, b, c) for a in (-1, 0, 1) for b in (-1, 0, 1) for c in (-1, 0, 1) if (a, b, c) != (0, 0, 0)]
    for _ in range(3):                                   # absorb single-block speckles
        for p in sorted(out):
            around = collections.Counter(out[q] for q in ((p[0]+a, p[1]+b, p[2]+c) for a, b, c in near) if q in out)
            if around and around[out[p]] < 2:
                out[p] = min(around, key=lambda k: (-around[k], k))
    return out

def steel(name): return isinstance(name, str) and name.startswith('rha:hardsteel')

def skins(tag, val, visit):
    """Visit every {Material|material:{Name}, Item|consumedItem:{id}} pair in a block entity."""
    if tag == 10:
        for name, t, v in val:
            if name in ('Material', 'material') and t == 10 and steel(nbt.get(v, 'Name')): visit(v, 'Name')
            elif name in ('Item', 'consumedItem') and t == 10 and steel(nbt.get(v, 'id')): visit(v, 'id')
            else: skins(t, v, visit)

def put(comp, name, value):
    for e in comp:
        if e[0] == name: e[2] = value; return

def convert(src, dst, armor_only=False):
    rootname, root = nbt.load(src)
    pal, blocks = nbt.get(root, 'palette')[1], nbt.get(root, 'blocks')[1]
    names = [nbt.get(p, 'Name') for p in pal]
    other = sorted({n for n in names if n.startswith('securitycraft:')} - ARMOR)
    if other: sys.exit('Review needed, functional SecurityCraft blocks present: ' + ', '.join(other))
    cells, touched = [], []
    for b in blocks:
        pos = tuple(nbt.get(b, 'pos')[1]); n = names[nbt.get(b, 'state')]
        found = []
        be = nbt.get(b, 'nbt')
        if be: skins(10, be, lambda c, k: found.append((c, k)))
        if n in ARMOR or (not armor_only and (steel(n) or found)):
            cells.append(pos); touched.append((b, pos, n, found))
    colour = paint(cells)
    index = {}
    def state(name):
        if name not in index:
            if name in names: index[name] = names.index(name)
            else: pal.append([['Name', 8, name]]); names.append(name); index[name] = len(pal) - 1
        return index[name]
    for b, pos, n, found in touched:
        c = colour[pos]
        if n in ARMOR:
            b[:] = [e for e in b if e[0] != 'nbt']
            put(b, 'state', state(c))
        elif steel(n): put(b, 'state', state(c))
        else:
            for comp, key in found: put(comp, key, c)
    # drop palette entries nothing uses any more
    used = sorted({nbt.get(b, 'state') for b in blocks}); remap = {o: i for i, o in enumerate(used)}
    nbt.get(root, 'palette')[1][:] = [pal[i] for i in used]
    for b in blocks: put(b, 'state', remap[nbt.get(b, 'state')])
    nbt.save(dst, rootname, root)
    return colour

if __name__ == '__main__':
    a = [x for x in sys.argv[1:] if not x.startswith('--')]
    c = convert(a[0], a[1], '--armor-only' in sys.argv)
    print(json.dumps(collections.Counter(c.values()), indent=1))
