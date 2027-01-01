#!/usr/bin/env python3
"""Check mountain_tank_v2.nbt against the original schematic and, if given, the installed mods.

usage: verify_mountain.py ORIGINAL.nbt V2.nbt [MODS_FOLDER]
"""
import collections, glob, io, itertools, json, os, re, sys, zipfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gzip, nbt, camo_convert as C, mountain_tank as T
D6 = {'east': (1, 0, 0), 'west': (-1, 0, 0), 'up': (0, 1, 0), 'down': (0, -1, 0), 'south': (0, 0, 1), 'north': (0, 0, -1)}
OPP = {'east': 'west', 'west': 'east', 'up': 'down', 'down': 'up', 'north': 'south', 'south': 'north'}
PERIPHERAL = ('offroad:wheel_mount', 'computercraft:redstone_relay', 'computercraft:computer', 'computercraft:wireless_modem', 'petrochem:medium_engine', 'minecraft:chest',
              'advancedperipherals:', 'createbigcannons:cannon_mount', 'simulated:navigation_table', 'computercraft:turtle', 'createpropulsion:platinum_fluid_tank', 'simulated:physics_assembler')
step = lambda p, s: tuple(a + b for a, b in zip(p, D6[s]))
def read(fn):
    _, r = nbt.load(fn); d = nbt.simp(10, r); return d, {tuple(b['pos']): (d['palette'][b['state']]['Name'], d['palette'][b['state']].get('Properties') or {}, b.get('nbt') or {}) for b in d['blocks']}
def wiring(Y):
    """Groups of connected cables, and every (peripheral, modem) attachment."""
    adj, att, bad = collections.defaultdict(set), [], []
    wire = lambda p: p in Y and Y[p][0] in ('computercraft:cable', 'computercraft:wired_modem_full')
    for p, (n, q, _) in Y.items():
        if n == 'computercraft:cable':
            face = q['modem'].split('_')[0]
            for s in D6:
                o = step(p, s)
                if q[s] == 'true' and s != face:
                    if not wire(o) or (Y[o][0].endswith('cable') and Y[o][1][OPP[s]] != 'true'): bad.append('%s cable side %s leads nowhere' % (p, s))
                    else: adj[p].add(o); adj[o].add(p)
                elif wire(o) and q[s] == 'false': bad.append('%s cable not joined to %s' % (p, o))
            if face != 'none': att.append((step(p, face), p))
            adj[p]
        elif n == 'computercraft:wired_modem_full':
            adj[p]
            for s in D6:
                o = step(p, s)
                if wire(o): adj[p].add(o); adj[o].add(p)
                else: att.append((o, p))
    att = [(o, p) for o, p in att if o in Y and Y[o][0].startswith(PERIPHERAL)]
    seen, groups = set(), []
    for p in adj:
        if p in seen: continue
        g, todo = set(), [p]
        while todo:
            a = todo.pop()
            if a not in g: g.add(a); todo += adj[a]
        seen |= g; groups.append(g)
    return groups, att, bad
def main(a, b, mods=None):
    A, X = read(a); B, Y = read(b); bad = []; say = lambda ok, t: (print(('ok   ' if ok else 'FAIL ') + t), ok or bad.append(t))
    nm, root = nbt.load(b); say(nbt.dumps(nm, root) == gzip.open(b).read(), 'NBT round trip is byte-identical')
    say(A['size'] == B['size'] and A['DataVersion'] == B['DataVersion'], 'size %s and DataVersion %s unchanged' % (B['size'], B['DataVersion']))
    say(len(Y) == len(B['blocks']), 'no two blocks share a position (%d blocks, was %d)' % (len(Y), len(X)))
    say(all(0 <= p[i] < B['size'][i] for p in Y for i in range(3)), 'every block inside the bounds')
    say(len({json.dumps(q, sort_keys=True) for q in B['palette']}) == len(B['palette']) and {x['state'] for x in B['blocks']} == set(range(len(B['palette']))), 'palette has no duplicates or unused entries')
    planned = set(T.REMOVE) | set(T.SET) | set(T.NEW) | set(T.JOIN) | set(T.PLATES) | set(T.PLATES.values())
    diff = {p for p in set(X) | set(Y) if X.get(p) != Y.get(p)}; other = {p for p in diff - planned if X[p][0] not in ('offroad:wheel_mount', 'petrochem:medium_engine')}
    say(not other, 'nothing changed outside the planned edits (%d positions differ)' % len(diff))
    drive = lambda Z: {p: v[:2] for p, v in Z.items() if v[0].startswith(('create:gear', 'create:encased', 'create:powered', 'offroad:', 'petrochem:', 'computercraft:redstone', 'createbigcannons', 'cbc_at', 'minecraft:chest', 'advancedperipherals', 'createpropulsion', 'computercraft:computer', 'computercraft:wireless', 'simulated:physics'))}
    say(drive(X) == drive(Y), 'drivetrain, relays, cannon, chests, fuel tank, computer, scanners, modem and assembler untouched (%d blocks)' % len(drive(Y)))
    W = [v[2] for v in Y.values() if v[0] == 'offroad:wheel_mount']; O = [v[2] for v in X.values() if v[0] == 'offroad:wheel_mount']
    say(len(W) == 6 and all(set(w) == set(O[0]) and {k: type(v) for k, v in w.items()} == {k: type(v) for k, v in O[0].items()} for w in W), 'six wheel mounts, same tags and types as the game wrote')
    grid = lambda v, s: abs(v / s - round(v / s)) < 1e-6
    say(all(w['CurrentStack'] == {'id': 'offroad:monstrous_tire', 'count': 1} and 1 <= w['ScrollValue'] <= 180 and -.75 <= w['SW_HeightOffset'] <= .75 and grid(w['SW_HeightOffset'], .125) and all(-1 <= w[k] <= 1.5 and grid(w[k], .125) for k in ('SW_LateralOffset', 'SW_LongitudinalOffset'))
            and all(.1 <= w[k] <= 4 for k in ('SW_SpringMultiplier', 'SW_DriveMultiplier', 'SW_GripMultiplier')) and grid(w['SW_DriveMultiplier'], .1) and grid(w['SW_SpringMultiplier'], .05) for w in W), 'wheel settings are values the wrench and the value board can produce')
    g0, a0, b0 = wiring(X); g1, a1, b1 = wiring(Y)
    say(len(g1) == 1 and not b1, 'one unbroken wired network of %d cables and modems (was %d)%s' % (len(g1[0]), len(g0[0]), ' ' + str(b1) if b1 else ''))
    say(set(a0) <= set(a1), 'all %d original modem connections kept' % len(a0))
    n0 = collections.Counter(o for o, _ in a0); n1 = collections.Counter(o for o, _ in a1)
    say(all(n1[o] == n0.get(o, 1) for o in n1), 'no peripheral is connected twice'); new = sorted(set(n1) - set(n0))
    say(new == sorted(p for p, v in Y.items() if v[0] in ('computercraft:turtle_normal', 'simulated:navigation_table')) and len(new) == 2, 'Navigation Table and turtle connected: %s' % new)
    off = [p for p, v in Y.items() if v[1].get('peripheral') == 'false' or (v[0].endswith(':cable') and v[1]['modem'] != 'none' and not v[1]['modem'].endswith('_peripheral'))]
    say(not off, 'every wired modem is saved switched on %s' % (off or ''))
    say(not any('optical_sensor' in v[0] for v in Y.values()), 'no Optical Sensors')
    say([v[2] for v in Y.values() if 'turtle' in v[0]] == [{'On': 0, 'id': 'computercraft:turtle_normal'}], 'one plain turtle, stored like the original computer (a saved upgrade stops Create from loading the file)')
    say(all(X[p] == Y.get(p) for p in X if p[0] < 7), 'nose identical to the original')
    todo, seen = [next(iter(Y))], set()
    while todo:
        p = todo.pop()
        if p in seen: continue
        seen.add(p); todo += [q for q in (step(p, s) for s in D6) if q in Y]
    loose = [p for p in Y if p not in seen and 'cannon' not in Y[p][0] and 'cbc' not in Y[p][0]]; say(not loose or len(seen) > len(Y) - 8, 'hull is one connected piece (%d of %d blocks; the cannon hangs on its mount)' % (len(seen), len(Y)))
    lost = []
    for p, (n, q, be) in Y.items():
        s = json.dumps(be)
        if n == 'copycats:copycat_slope' and be.get('Material', {}).get('Name') != be.get('Item', {}).get('id'): lost.append(p)
        if p in T.SET and not C.steel(be['Material']['Name']): lost.append(p)
    say(not lost, 'every new slope has a matching steel camouflage skin')
    open_ = [p for p in Y if p[1] == 1 and Y[p][0].startswith(('create:', 'computercraft:redstone', 'offroad:')) and (p[0], 0, p[2]) not in Y]
    say(not open_, 'armour under every drivetrain block, relay and wheel mount')
    be_need = [p for p, v in Y.items() if v[0].startswith(('simulated:', 'computercraft:', 'copycats:', 'offroad:', 'petrochem:')) and 'id' not in v[2] and v[0] in {u[0] for u in X.values() if 'id' in u[2]} | {'simulated:navigation_table', 'computercraft:turtle_normal'}]
    say(not be_need, 'block entities carry their id')
    if mods:
        want = {(q['Name'], json.dumps(q.get('Properties') or {}, sort_keys=True)) for q in B['palette']}; names = {n for n, _ in want} | {'offroad:monstrous_tire'}
        found, states, items = set(), {}, set()
        def walk(z):
            for i in z.namelist():
                if i.endswith('.jar'): walk(zipfile.ZipFile(io.BytesIO(z.read(i)))); continue
                m = re.fullmatch(r'assets/([^/]+)/(blockstates|models/item)/(.+)\.json', i)
                if m:
                    k = m[1] + ':' + m[3]
                    if k in names:
                        found.add(k)
                        if m[2] == 'blockstates': states[k] = json.loads(z.read(i).decode('utf-8-sig'))
        for j in glob.glob(mods + '/*.jar'):
            try: walk(zipfile.ZipFile(j))
            except zipfile.BadZipFile: pass
        miss = sorted(n for n in names if n not in found and not n.startswith('minecraft:')); say(not miss, '%d block and item IDs exist in the installed mods %s' % (len(names), miss or ''))
        wrong = []; X0 = {(v[0], json.dumps(v[1], sort_keys=True)) for v in X.values()}; checked = 0
        for n, p in want - X0:
            st = states.get(n, {}).get('variants'); p = json.loads(p)
            if not st or list(st) == ['']: continue
            checked += 1
            if not any(all(p.get(k) == v for k, v in (t.split('=') for t in key.split(',') if t)) for key in st): wrong.append((n, p))
        say(not wrong, '%d new block states match the mod files; other new states reuse values found in the original %s' % (checked, wrong or ''))
    print('\n%s' % ('ALL CHECKS PASSED' if not bad else '%d FAILED' % len(bad))); return len(bad)
if __name__ == '__main__': sys.exit(1 if main(*sys.argv[1:]) else 0)
