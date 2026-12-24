"""What the terrain scripts share: noise, distances and writing the maps. Needs numpy, pillow, scipy.

A map is a picture, one pixel per column: red = kind of ground, green = tone (128 = plain),
blue = height in steps (128 = the node's height). Kinds are numbered as in
data/terrain/yard_ground.tres. Everything is in metres, +x east, +z south, 0,0 the middle of the yard.
"""
import numpy as np, os, re
from PIL import Image
from scipy.ndimage import map_coordinates

OUT = os.path.join(os.path.dirname(__file__), '../../levels/yard/terrain/')
ASPHALT, TAR, SLAB, PALE, DIRT, GRAVEL, GAP, PAINT, PUDDLE, MOSS, ROCK, GRASS, SCREE, RUBBLE = range(14)

def noise(shape, size, octaves=3, seed=0):
    """Smooth noise, 0..1, features about `size` pixels wide."""
    r = np.random.default_rng(seed); out = np.zeros(shape); a = 1.0
    for _ in range(octaves):
        g = r.random((int(shape[0] / size) + 3, int(shape[1] / size) + 3))
        z, x = np.mgrid[0:shape[0], 0:shape[1]] / size
        out += a * map_coordinates(g, [z, x], order=1); a *= .5; size = max(size / 2, 1)
    return (out - out.min()) / (out.max() - out.min())

def write_points(name, points):
    """x, y, z, size of each copy, as a VoxelScatterPoints resource (its uid is kept)."""
    path = OUT + name; uid = re.search(r' uid="[^"]+"', open(path).readline()) if os.path.exists(path) else None
    flat = ', '.join(str(round(float(v), 3)) for p in points for v in p)
    open(path, 'w').write(f'''[gd_resource type="Resource" script_class="VoxelScatterPoints" format=3{uid[0] if uid else ''}]

[ext_resource type="Script" path="res://voxel/spawning/voxel_scatter_points.gd" id="1"]

[resource]
script = ExtResource("1")
points = PackedVector4Array({flat})
''')

def road_distance(x, z, pts):
    best = np.full(x.shape, 1e9)
    for (ax, az), (bx, bz) in zip(pts, pts[1:]):
        t = np.clip(((x - ax) * (bx - ax) + (z - az) * (bz - az)) / ((bx - ax) ** 2 + (bz - az) ** 2), 0, 1)
        best = np.minimum(best, np.hypot(x - ax - t * (bx - ax), z - az - t * (bz - az)))
    return best

def grid(cell, x0, x1, z0, z1):
    """X and Z (m) of the middle of every column of a map over this ground."""
    z, x = np.mgrid[0:round((z1 - z0) / cell), 0:round((x1 - x0) / cell)]
    return x0 + (x + .5) * cell, z0 + (z + .5) * cell

def box_distance(x, z, x0, z0, x1, z1):
    """Metres outside a rectangle (negative inside)."""
    dx = np.maximum(x0 - x, x - x1); dz = np.maximum(z0 - z, z - z1)
    return np.where((dx > 0) & (dz > 0), np.hypot(dx, dz), np.maximum(dx, dz))

def write(name, kind, tone, high):
    pixels = [np.clip(v, 0, 255).astype(np.uint8) for v in (kind, tone, high)]
    Image.fromarray(np.stack(pixels, -1)).save(OUT + name)

# The junk field behind the north gate (x0, z0, x1, z1); make_yard.py raises the cliffs round it.
FIELD = (-28.0, -82.0, 36.0, -36.0)
GATE_X = 4.0
