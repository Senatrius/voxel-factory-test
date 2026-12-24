#!/usr/bin/env python3
"""Draws the yard's ground (levels/yard/terrain/*.png) for VoxelTerrain. Needs numpy, pillow, scipy.

  python3 tools/terrain/make_yard.py

See terrain_lib.py for what a map is; make_field.py draws the junk field's ground.
"""
import numpy as np
from terrain_lib import *

R = np.random.default_rng(12)

# ---------------------------------------------------------------- the yard's floor
CELL = .08; W, D = 66.0, 60.0
w, d = round(W / CELL), round(D / CELL)
Z, X = np.mgrid[0:d, 0:w]; X = (X + .5) * CELL - W / 2; Z = (Z + .5) * CELL - D / 2
kind = np.full((d, w), ASPHALT, np.uint8); tone = np.full((d, w), 128.); high = np.zeros((d, w))
jx = (noise((d, w), 9, 3, 1) - .5) * .5; jz = (noise((d, w), 9, 3, 2) - .5) * .5     # ragged edges
chipped = noise((d, w), 10, 3, 6); rough = noise((d, w), 60, 4, 3); fine = noise((d, w), 14, 3, 4)

ROAD = [(-3, 34), (-3, 8), (2, -8), (4, -34)]
road = road_distance(X + jx * 1.5, Z + jz * 1.5, ROAD)

def blob(cx, cz, rx, rz, ragged=1.0):
    """A patch: a box with its corners knocked off and its edges ragged, never two alike."""
    a = R.uniform(-.35, .35); u = (X - cx) * np.cos(a) + (Z - cz) * np.sin(a); v = -(X - cx) * np.sin(a) + (Z - cz) * np.cos(a)
    u = np.abs(u + jx * ragged) / rx; v = np.abs(v + jz * ragged) / rz
    return (np.maximum(u, v) < 1) & (u + v < R.uniform(1.35, 1.9))

# Asphalt everywhere, mended for fifty years: patch over patch, each its own grey, some sunk a
# little, some with a gap around them.
patch_id = np.zeros((d, w), int); n = 0
for size, count in ((3.4, 60), (2.0, 130), (1.0, 230), (.5, 260)):
    for _ in range(count):
        cx, cz = R.uniform(-W / 2, W / 2), R.uniform(-D / 2, D / 2)
        m = blob(cx, cz, size * R.uniform(.5, 1.2), size * R.uniform(.4, 1.0), .8 if size > 1 else .5)
        n += 1; patch_id[m] = n
        pick = R.random()
        kind[m] = TAR if pick < .26 else GRAVEL if pick < .36 else SLAB if pick < .44 else ASPHALT
        tone[m] = 128 + R.uniform(-34, 30); high[m] = -1 if R.random() < .35 else 0
edge = (patch_id != np.roll(patch_id, 1, 0)) | (patch_id != np.roll(patch_id, 1, 1))
seam = edge & (noise((d, w), 22, 2, 5) > .62)

# Concrete: slabs of every size (split, and split again), a few broken up, a few gone.
def slabs(x0, z0, x1, z1, small):
    out = []; todo = [(x0, z0, x1, z1)]
    while todo:
        a, b, c, e = todo.pop(); lx, lz = c - a, e - b
        if max(lx, lz) > small * R.uniform(.9, 2.2):
            t = R.uniform(.32, .68)
            if lx > lz * R.uniform(.7, 1.4): m = a + lx * t; todo += [(a, b, m, e), (m, b, c, e)]
            else: m = b + lz * t; todo += [(a, b, c, m), (a, m, c, e)]
        else: out.append((a, b, c, e))
    return out
def concrete(x0, z0, x1, z1, small=1.9, worn=.12):
    area = (X + jx * 1.3 > x0) & (X + jx * 1.3 < x1) & (Z + jz * 1.3 > z0) & (Z + jz * 1.3 < z1)
    for a, b, c, e in slabs(x0 - .5, z0 - .5, x1 + .5, z1 + .5, small):
        wob = .12
        m = area & (X + jx * wob >= a) & (X + jx * wob < c) & (Z + jz * wob >= b) & (Z + jz * wob < e)
        t = 128 + R.uniform(-22, 24); h = R.choice([0, 0, 0, -1]); k = SLAB if R.random() < .72 else PALE
        kind[m] = k; tone[m] = t; high[m] = h; seam[m] = False
        inner = np.minimum(np.minimum(X + jx * wob - a, c - X - jx * wob), np.minimum(Z + jz * wob - b, e - Z - jz * wob))
        gap = m & (inner < CELL * .5); seam[gap & (chipped > .40)] = True
        if R.random() < worn * 2:                         # cracked: lines between scattered points
            p = np.stack([R.uniform(a, c, 5), R.uniform(b, e, 5)], 1); zz, xx = np.nonzero(m)
            if len(zz) == 0: continue
            dd = np.sort(np.hypot(X[zz, xx, None] + jx[zz, xx, None] - p[:, 0], Z[zz, xx, None] + jz[zz, xx, None] - p[:, 1]), 1)
            seam[zz, xx] |= dd[:, 1] - dd[:, 0] < CELL * .8
            who = np.argmin(np.hypot(X[zz, xx, None] + jx[zz, xx, None] - p[:, 0], Z[zz, xx, None] + jz[zz, xx, None] - p[:, 1]), 1)
            tone[zz, xx] += R.uniform(-12, 12, 5)[who]; high[zz, xx] = np.array(R.choice([0, 0, -1, -2], 5))[who]
            if R.random() < .4: gone = who == 0; kind[zz[gone], xx[gone]] = DIRT; high[zz[gone], xx[gone]] = -2; seam[zz[gone], xx[gone]] = False
concrete(3.6, -8.6, 21, 9.2)                 # the shed's apron
concrete(-24.5, -18, -13.4, 3.6, 2.6, .2)    # the scrap bays
concrete(-6.5, 19.5, 1.5, 30, 2.4)           # inside the south gate

# Dirt along the edges and in from the cliffs, grass where nobody drives.
away = np.minimum.reduce([X + 24.5, 30.5 - X, Z + 24.5, 24.5 - Z])
wild = away + (rough - .5) * 9 + (fine - .5) * 2
for limit, k in ((2.6, DIRT), (1.2, GRAVEL), (.2, MOSS)):
    m = (wild < limit) & (road > 3.6) & ~((X > 3.6) & (X < 21) & (Z > -8.6) & (Z < 9.2)) & ~((X < -13.4) & (Z > -18) & (Z < 3.6))
    kind[m] = k; tone[m] = 128 + (fine[m] - .5) * 60; seam[m] = False; high[m] = np.round((fine[m] - .7) * 3).clip(-2, 0)
soft = (rough > .74) & (road > 4.2) & (kind != SLAB) & (kind != PALE) & (X < 3)
kind[soft] = DIRT; seam[soft] = False; tone[soft] = 128 + (fine[soft] - .5) * 50; high[soft] = -1

# Worn yellow paint: a frame round the crucible and the machines, the road's edge, hatching.
def paint(m, keep=.62):
    m = m & (noise((d, w), 5, 2, int(m.sum()) % 97) < keep) & np.isin(kind, (ASPHALT, TAR, SLAB, PALE)) & ~seam
    kind[m] = PAINT; tone[m] = 128 + (fine[m] - .5) * 60
def frame(x0, z0, x1, z1, t=.14):
    out = (X > x0) & (X < x1) & (Z > z0) & (Z < z1); return out & ~((X > x0 + t) & (X < x1 - t) & (Z > z0 + t) & (Z < z1 - t))
paint(frame(7.1, -1.5, 10.2, 2.1)); paint(frame(12.6, -5.7, 19.4, 5.6))
paint((np.abs(road_distance(X, Z, ROAD) - 3.2) < .08) & (Z > -23) & (Z < 23), .45)
paint(frame(1, -23.6, 7.2, -20.6) | ((X > 1) & (X < 7.2) & (Z > -23.6) & (Z < -20.6) & (((X + Z) % .9) < .24)), .5)

# Seams and cracks: a dark gap, with moss in some.
kind[seam] = GAP; high[seam] = -2; tone[seam] = 118 + (fine[seam] - .5) * 60
m = seam & (noise((d, w), 30, 2, 8) > .62); kind[m] = MOSS; high[m] = -2

# Puddles stand level in the low places.
for cx, cz, rx, rz in ((-6.5, -2.5, 3.4, 1.7), (3.2, 5.2, 1.8, 1.1), (-9.5, 9.5, 2.6, 1.6), (0.5, -14.5, 2.2, 1.5), (9.5, 14.0, 2.8, 1.5), (-1.0, 16.5, 1.5, 1.0), (24.5, 3.0, 1.6, 2.4), (-12.6, -8.0, 1.3, 2.1)):
    f = ((X - cx) / rx) ** 2 + ((Z - cz) / rz) ** 2 + (noise((d, w), 16, 3, 40 + int(cx * 3)) - .5) * 1.5
    m = f < .8; kind[m] = PUDDLE; tone[m] = 128; high[m] = -1
    damp = (f < 1.15) & ~m; tone[damp] = tone[damp] * .72
high += 128
write('ground.png', kind, tone, high)

# Where weeds grow, for the scatter: x, z (m), size.
spots = np.argwhere(((kind == MOSS) | (kind == GAP) | (kind == DIRT)) & (road > 1.5))
R.shuffle(spots); weeds = []
for z, x in spots:
    k = kind[z, x]; near = np.exp(-max(away[z, x], 0) / 3.0)
    chance = {MOSS: .05, GAP: .006, DIRT: .004}[k] * (0.4 + 2.2 * near)
    if 7 < X[z, x] < 21 and -6.5 < Z[z, x] < 6.5: continue
    if len(weeds) < 2600 and R.random() < chance * .16: weeds.append((X[z, x], Z[z, x], R.uniform(.7, 1.35)))
write_points('weeds.tres', [(x, 0, z, s) for x, z, s in weeds]); print('weeds', len(weeds))

# ---------------------------------------------------------------- cliffs and hills around it and the field
CELL = .4; STEP = .2; MAP = (-88.0, 88.0, -156.0, 84.0)          # x0, x1, z0, z1; the node stands at its middle
X, Z = grid(CELL, *MAP); d, w = X.shape
big = noise((d, w), 40, 4, 21); mid = noise((d, w), 10, 3, 22); small = noise((d, w), 3, 2, 23)
wob = (big - .5) * 20 + (mid - .5) * 6
ragged = np.minimum(wob * .6, 2.5)
yard_edge = np.maximum(-26.5 - X, -26.5 - Z)                    # the yard's cliffs are west and north
field_edge = box_distance(X, Z, *FIELD) - 9 * np.clip(noise((d, w), 26, 2, 24) - .42, 0, 1)      # bays bitten into the cliffs
edge = np.minimum(yard_edge, field_edge) + ragged
def cliff(dist, tall):                       # ledges: steep, flat, steep
    t = np.clip(dist / 11, 0, 1) * 3; f = np.floor(t); s = np.clip((t - f) * 3.2, 0, 1)
    return (f + s) / 3 * tall
# The ridge between the two stays low enough to see the plant over it.
tall = 14 + (big - .5) * 9; ridge = np.clip((Z - FIELD[1]) / 12, 0, 1) * np.clip((FIELD[3] + 14 - Z) / 6, 0, 1) * (X > -30) * (X < 38)
tall = np.where(ridge > 0, np.minimum(tall, 14 - 3 * ridge), tall)
h = cliff(edge, tall)
yardside = np.clip((Z + 34) / 6, 0, 1); east = X - 34 + wob; south = Z - 30 + wob
h = np.maximum(h, yardside * (np.clip(east - 4, 0, 30) * .16 + (np.clip(east - 4, 0, 1)) * (mid - .4) * 1.2))
h = np.maximum(h, np.clip(south - 4, 0, 40) * .10 + (np.clip(south - 4, 0, 1)) * (mid - .4) * 1.0)
h += np.where(h > .6, (small - .5) * 1.1 + (mid - .5) * 1.6, 0)
# The cutting between the yard and the field, and the road south.
def cut(dist, width, soft): return np.clip((dist - width) / soft, 0, 1)
h = np.where((Z < -10) & (Z > FIELD[3] - 4), h * cut(np.abs(X - GATE_X), 6.0, 2.2), h)
h = np.where(Z > 10, h * cut(np.abs(X + 3), 5.0, 8.0), h)
plateau = (X > -6) & (X < 32) & (Z < FIELD[1] - 6) & (Z > FIELD[1] - 36); h = np.where(plateau, 6.0, h)     # the plant stands here
out_yard = box_distance(X, Z, -25, -25, 30, 24); outside = np.minimum(out_yard, field_edge)
h = np.where(outside > 26, np.round(h), h)             # far off, broad steps: fewer faces
steps = np.round(np.clip(h, 0, 25) / STEP)
inside = ((X > -24.6) & (X < 32.8) & (Z > -24.6) & (Z < 29.8) | (X > -33.6) & (X < 41.6) & (Z > -87.6) & (Z < -24.6)) & (steps < 2)
slope = np.maximum.reduce([np.abs(steps - np.roll(steps, s, a)) for s in (1, -1) for a in (0, 1)])
k = np.where(slope > 5, ROCK, np.where(slope > 2, SCREE, GRASS)); k = np.where((steps < 3) & (slope <= 2), np.where(mid > .55, GRASS, DIRT), k)
k = np.where(road_distance(X, Z, [(-3, 24), (-3, 90)]) < 3.6, ASPHALT, k)
t = 128 + (mid - .5) * 70 + (small - .5) * 40
steps = steps + 60; steps[inside] = 59                 # under the finer ground
write('hills.png', k, t, steps)
# Pines: on the grass above the cliffs, none in the yard's face.
trees = []; ok = (k == GRASS) & (steps > 60 + 12) & (outside < 34) & ((X < 0) | (Z < -20))
cand = np.argwhere(ok); R.shuffle(cand)
for z, x in cand:
    p = (X[z, x], Z[z, x])
    if plateau[max(z-6,0):z+7, max(x-6,0):x+7].any(): continue
    if all((p[0] - q[0]) ** 2 + (p[1] - q[1]) ** 2 > 2.6 ** 2 for q in trees) and R.random() < .25 + big[z, x] * .7:
        trees.append((p[0], p[1], (steps[z, x] - 60) * STEP, R.uniform(.75, 1.3)))
    if len(trees) >= 380: break
write_points('trees.tres', [(x, y, z, s) for x, z, y, s in trees]); print('trees', len(trees), 'ground', kind.shape, 'hills', k.shape)

# ---------------------------------------------------------------- the mounds under the scrap heaps
# 8 cm columns, 4 cm steps; the back is on the left. scrap_mound.tscn has the matching shape.
CELL = .08; w, d = 72, 80
Z, X = np.mgrid[0:d, 0:w]; X = (X + .5) * CELL; Z = (Z + .5) * CELL - d * CELL / 2
lump = noise((d, w), 9, 3, 61)
h = .8 * np.clip(1 - np.clip(X / 4.0, 0, 1.4) ** 1.7, 0, 1) * (1 - .4 * np.clip(np.abs(Z) / 3.2, 0, 1) ** 3) + (lump - .5) * .14
h = np.where(h < .05, -.08, h); speck = np.random.default_rng(3).random((d, w))
write('mound.png', np.where(speck < .10, GRAVEL, np.where(lump > .72, DIRT, RUBBLE)), 118 + (lump - .5) * 70 - 30 * (speck > .94), np.round(h / .04) + 128)
