#!/usr/bin/env python3
"""Draws the junk field's ground (levels/yard/terrain/field*.png, field_weeds.tres) for VoxelTerrain.

  python3 tools/terrain/make_field.py

See terrain_lib.py for what a map is.
"""
import numpy as np
from terrain_lib import *

R = np.random.default_rng(31)
CELL = .08; MAP = (-34.0, 42.0, -88.0, -30.0)                   # x0, x1, z0, z1
X, Z = grid(CELL, *MAP); shape = X.shape
rough = noise(shape, 70, 4, 71); fine = noise(shape, 14, 3, 72); lump = noise(shape, 6, 2, 73); patch = noise(shape, 34, 3, 74)
jx = (fine - .5) * 2.4; jz = (lump - .5) * 1.6

# Dirt, trodden and driven into greys and browns, with gravel tipped in the wet places.
kind = np.full(shape, DIRT); tone = 118 + (rough - .5) * 70 + (fine - .5) * 34; high = np.where(fine < .24, -1, np.where(lump > .86, 1, 0))
gravel = (patch > .60) | (lump > .80) & (rough > .5)
kind[gravel] = GRAVEL; tone[gravel] = 116 + (fine[gravel] - .5) * 60
# Crumbs of whatever was dumped here.
speck = np.random.default_rng(5).random(shape)
m = (speck < .012) & (patch < .8); kind[m] = RUBBLE; high[m] = 1; tone[m] = 100 + speck[m] * 4000

# Two concrete pads, broken up, sinking.
for x0, z0, x1, z1 in ((-20, -66, -9, -55), (17, -57, 27, -48)):
    area = box_distance(X + jx * .7, Z + jz * .7, x0, z0, x1, z1) < 0
    px = (X - x0 + (rough - .5) * .5) // 2.2; pz = (Z - z0 + (rough - .5) * .5) // 2.0
    pick = np.random.default_rng(int(x1) + 100).random((40, 40)); here = pick[px.astype(int) % 40, pz.astype(int) % 40]
    m = area & (here < .8) & (lump < .84)
    kind[m] = np.where(here[m] < .25, PALE, SLAB); tone[m] = 100 + here[m] * 50; high[m] = np.where(here[m] < .3, -1, 0)
    gap = m & ((px != np.roll(px, 1, 1)) | (pz != np.roll(pz, 1, 0))); kind[gap] = GAP; high[gap] = -2

# The road comes in asphalt and gives up; from there on, ruts round the big heap.
track = [(4, -30), (4, -42), (-6, -49), (-9, -60), (-3, -71), (8, -72), (17, -63), (15, -50), (4, -43)]
way = road_distance(X + jx * .5, Z + jz * .5, track)
worn = way < 2.6
kind[worn & (kind != SLAB) & (kind != PALE) & (fine < .62)] = DIRT; tone[worn] -= 12
rut = (np.abs(way - .95) < .30) & (kind != SLAB) & (kind != PALE); kind[rut] = DIRT; tone[rut] = 92 + (lump[rut] - .5) * 30; high[rut] = -2
asphalt = (road_distance(X + jx * .8, Z, [(4, -28), (4, -40)]) < 3.9 - np.clip(-Z - 35, 0, 9) * .45) & (patch < .74)
kind[asphalt] = np.where(rough[asphalt] > .62, TAR, ASPHALT); tone[asphalt] = 120 + (rough[asphalt] - .5) * 60; high[asphalt] = 0
crack = asphalt & (np.abs(fine - .5) < .018); kind[crack] = GAP; high[crack] = -2

# Weeds and moss along the cliffs, where nobody drives.
wild = -box_distance(X, Z, *FIELD) + (rough - .5) * 11 + (fine - .5) * 2
m = (wild < 3.0) & (way > 3.2) & ~asphalt; kind[m] = np.where(fine[m] > .45, GRASS, DIRT); tone[m] = 118 + (fine[m] - .5) * 60
m = (wild < .6) & (way > 3.2) & ~asphalt; kind[m] = MOSS

# Puddles in the ruts and the low places.
for cx, cz, rx, rz in ((-4.6, -48.4, 2.6, 1.3), (-9.2, -57, 1.2, 2.6), (13.5, -67.5, 2.6, 1.6), (16.5, -53, 1.3, 2.4), (3, -73.5, 3.0, 1.4), (-20, -45, 2.0, 1.4), (28, -74, 2.4, 1.6), (6.4, -39.5, 1.5, 1.0)):
    f = ((X - cx) / rx) ** 2 + ((Z - cz) / rz) ** 2 + (fine - .5) * 1.7
    m = f < .8; kind[m] = PUDDLE; tone[m] = 128; high[m] = -1
    damp = (f < 1.2) & ~m; tone[damp] *= .74
write('field.png', kind, tone, high + 128)

spots = np.argwhere(((kind == MOSS) | (kind == GRASS) | (kind == GAP)) & (way > 1.6)); R.shuffle(spots); weeds = []
for z, x in spots:
    if len(weeds) >= 2200: break
    if R.random() < {MOSS: .02, GRASS: .012, GAP: .004}[kind[z, x]]: weeds.append((X[z, x], 0, Z[z, x], R.uniform(.7, 1.4)))
write_points('field_weeds.tres', weeds); print('weeds', len(weeds), 'field', shape)

# The mound under the big heap in the middle: 12 cm columns, 6 cm steps, all round.
# field_mound.tscn has the matching shape.
CELL = .12; n = 124
X, Z = grid(CELL, -n * CELL / 2, n * CELL / 2, -n * CELL / 2, n * CELL / 2); lump = noise((n, n), 9, 3, 61); broad = noise((n, n), 40, 2, 62)
r = np.hypot(X, Z) / 6.6
h = 2.0 * np.clip(1 - r ** 1.5, 0, 1) + (lump - .5) * .2; h = np.where(h < .07, -.12, h); speck = np.random.default_rng(3).random((n, n))
write('field_mound.png', np.where(speck < .10, GRAVEL, np.where(lump > .7, DIRT, RUBBLE)), 118 + (lump - .5) * 70 - 30 * (speck > .94), np.round(h / .06) + 128)
