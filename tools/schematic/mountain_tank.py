#!/usr/bin/env python3
"""Build mountain_tank_v2.nbt from the original schematic (which is only read).

usage: mountain_tank.py ORIGINAL.nbt OUTPUT.nbt

Every coordinate stays the same as in the original, so front is still -x and the
middle line is still z = 5. Only the edits below are made.
"""
import copy, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nbt
from camo_convert import G, O, B, D, K

# --- running gear ------------------------------------------------------------------
RPM = 128
WHEEL = dict(tire='offroad:monstrous_tire', strength=50, height=-0.375, out=1.0, spring=0.6, drive=3.5, grip=1.0)
SHIFT = {7: -0.5, 11: -0.5, 14: 0.5}          # wheel centres along x, in blocks; + is toward the rear

def steel(c): return (c, {}, None)
def slope(c, facing):                         # thick side toward `facing`, sloped underside
    return ('copycats:copycat_slope', {'half': 'top', 'facing': facing, 'waterlogged': 'false'}, skin(c))
def skin(c):
    return [['Item', 10, [['count', 3, 1], ['id', 8, c]]], ['Material', 10, [['Name', 8, c]]], ['id', 8, 'copycats:copycat'], ['EnableCT', 1, 1]]
def cable(*sides, modem='none'):
    p = {s: 'true' if s in sides else 'false' for s in ('north', 'south', 'east', 'west', 'up', 'down')}
    return ('computercraft:cable', dict(p, cable='true', modem=modem, waterlogged='false'), [['id', 8, 'computercraft:cable']])
MODEM = ('computercraft:wired_modem_full', {'modem': 'false', 'peripheral': 'false'}, [['id', 8, 'computercraft:wired_modem_full']])
def sensor(target): return ('simulated:optical_sensor', {'facing': 'west', 'target': target, 'powered': 'false'}, [['id', 8, 'simulated:optical_sensor']])
TABLE = ('simulated:navigation_table', {'facing': 'up'}, [['id', 8, 'simulated:navigation_table']])

REMOVE = [(9, 0, 2), (9, 0, 8)]                                       # lowest ladder rung
REMOVE += [(x, 0, z) for x in (7, 11, 14) for z in (2, 8)]            # blocks under the wheels
REMOVE += [(15, 0, z) for z in range(3, 8)]                           # tail cut back one block
REMOVE += [(16, 1, z) for z in range(3, 8)]                           # plates that hung on the old tail

SET = {}
for x in (7, 11, 14):                                                 # V-shaped sides under the wheel mounts
    SET[(x, 0, 3)] = lambda c: slope(c, 'south')
    SET[(x, 0, 7)] = lambda c: slope(c, 'north')
for z in (4, 5, 6): SET[(14, 0, z)] = lambda c: slope(c, 'west')      # tail slope, two blocks high
for z in range(2, 9): SET[(15, 1, z)] = lambda c: slope(c, 'west')
NEW = {(9, 0, 4): steel(O), (12, 0, 4): steel(G), (9, 0, 6): steel(G), (12, 0, 6): steel(B)}   # close the belly gaps
# sensors: three looking forward at the bottom of the nose, two looking down ahead of it
for z in (3, 5, 7): NEW[(6, 0, z)] = sensor('wall')
for z in (3, 7): NEW[(4, 2, z)] = sensor('floor')
# their wiring, all behind the outer nose armour except the two modems the down sensors sit on
# (a full-block modem would also touch the front wheel mounts and list them twice)
for z in (3, 5, 7): NEW[(6, 1, z)] = cable('up', 'down', modem='down_off')
NEW.update({(5, 2, 3): MODEM, (5, 2, 7): MODEM,
            (6, 2, 3): cable('down', 'east', 'west', 'south'), (6, 2, 7): cable('down', 'east', 'west'),
            (6, 2, 5): cable('down', 'north'), (6, 2, 4): cable('south', 'east', 'north'),
            (13, 3, 4): TABLE, (14, 3, 4): MODEM})
JOIN = {(7, 2, 3): 'west', (7, 2, 7): 'west', (7, 2, 4): 'west', (14, 2, 4): 'up'}    # existing cables that gain a side
PLATES = {(x, 2, z): (x, 4, z + (1 if z == 1 else -1)) for x in (10, 11, 12) for z in (1, 9)}   # above the tires

def colour_of(name, be):
    if name.startswith('rha:hardsteel'): return name
    m = nbt.get(be, 'Material') if be else None
    return nbt.get(m, 'Name') if m else G

def setv(comp, name, tag, v):
    for e in comp:
        if e[0] == name: e[1], e[2] = tag, v; return
    comp.append([name, tag, v])

def build(src, dst, rpm=RPM, wheel=WHEEL, shift=SHIFT):
    rootname, root = nbt.load(src)
    pal, blocks = nbt.get(root, 'palette')[1], nbt.get(root, 'blocks')[1]
    key = lambda n, p: (n, tuple(sorted((p or {}).items())))
    index = {key(nbt.get(p, 'Name'), nbt.simp(10, nbt.get(p, 'Properties') or [])): i for i, p in enumerate(pal)}
    def state(n, p):
        k = key(n, p)
        if k not in index:
            pal.append(([['Properties', 10, [[a, 8, v] for a, v in p.items()]]] if p else []) + [['Name', 8, n]])
            index[k] = len(pal) - 1
        return index[k]
    at = {tuple(nbt.get(b, 'pos')[1]): b for b in blocks}
    name = lambda p: nbt.get(pal[nbt.get(at[p], 'state')], 'Name')
    def put(p, spec):
        n, props, be = spec
        b = [['state', 3, state(n, props)], ['pos', 9, [3, list(p)]]]
        if be: b.append(['nbt', 10, copy.deepcopy(be)])
        if p in at: at[p][:] = b
        else: at[p] = b; blocks.append(b)
    for p in REMOVE:
        b = at.pop(p); blocks.remove(b)
    for p, f in SET.items(): put(p, f(colour_of(name(p), nbt.get(at[p], 'nbt'))))
    for p, spec in NEW.items(): put(p, spec)
    for p, side in JOIN.items():
        props = nbt.simp(10, nbt.get(pal[nbt.get(at[p], 'state')], 'Properties')); props[side] = 'true'
        setv(at[p], 'state', 3, state('computercraft:cable', props))
    for a, c in PLATES.items():
        b = at.pop(a); at[c] = b; setv(b, 'pos', 9, [3, list(c)])
        cp = nbt.get(nbt.get(b, 'nbt'), 'ControllerPos')
        if cp: cp[:] = [cp[0] + c[0] - a[0], cp[1] + c[1] - a[1], cp[2] + c[2] - a[2]]
    for p, b in at.items():
        n, be = name(p), nbt.get(b, 'nbt')
        if n == 'offroad:wheel_mount':
            s = 1 if p[2] < 5 else -1        # the wrench's "lateral" axis is clockwise of the facing
            setv(nbt.get(be, 'CurrentStack'), 'id', 8, wheel['tire']); setv(be, 'ScrollValue', 3, wheel['strength'])
            for k, v in (('LateralOffset', s * shift[p[0]]), ('LongitudinalOffset', wheel['out']), ('HeightOffset', wheel['height']),
                         ('SpringMultiplier', wheel['spring']), ('DriveMultiplier', wheel['drive']), ('GripMultiplier', wheel['grip'])):
                setv(be, 'SW_' + k, 6, float(v))
        elif n == 'petrochem:medium_engine': setv(be, 'ScrollValue', 3, rpm)
    # litter saved with the original: two dropped items and one loose ladder block
    nbt.get(root, 'entities')[1][:] = []; nbt.get(root, 'sub_levels')[1][:] = []
    used = sorted({nbt.get(b, 'state') for b in blocks}); remap = {o: i for i, o in enumerate(used)}
    pal[:] = [pal[i] for i in used]
    for b in blocks: setv(b, 'state', 3, remap[nbt.get(b, 'state')])
    nbt.save(dst, rootname, root)

if __name__ == '__main__': build(sys.argv[1], sys.argv[2])
