"""Writes the placeholder props in assets/voxels/props as flat-colour MagicaVoxel models,
until hand-made models replace them.

Usage: python3 tools/make_placeholder_props.py [output folder]   (default: assets/voxels/props)

Coordinates are Godot-style: x right, y up, z towards the viewer (front = +z).
Palette indices follow the order of the m.color() calls in each model; the presets in
data/props map those indices to materials and parts (e.g. AC unit index 10 = compressor), so
keep the order when editing a model, or update its preset."""
import math, struct, sys, os

class Model:
    def __init__(self, sx, sy, sz):
        self.size = (sx, sy, sz)
        self.cells = {}
        self.palette = [(0, 0, 0)]
    def color(self, rgb):
        if rgb in self.palette: return self.palette.index(rgb)
        self.palette.append(rgb); return len(self.palette) - 1
    def set(self, x, y, z, c):
        sx, sy, sz = self.size
        if 0 <= x < sx and 0 <= y < sy and 0 <= z < sz: self.cells[(x, y, z)] = c
    def clear(self, x, y, z): self.cells.pop((x, y, z), None)
    def box(self, x0, y0, z0, x1, y1, z1, c):
        for x in range(x0, x1 + 1):
            for y in range(y0, y1 + 1):
                for z in range(z0, z1 + 1): self.set(x, y, z, c)
    def shell(self, x0, y0, z0, x1, y1, z1, c):
        for x in range(x0, x1 + 1):
            for y in range(y0, y1 + 1):
                for z in range(z0, z1 + 1):
                    if x in (x0, x1) or y in (y0, y1) or z in (z0, z1): self.set(x, y, z, c)
    def ring(self, x0, y, z0, x1, z1, c):
        """The outer edge of a horizontal rectangle (a band around a box)."""
        for x in range(x0, x1 + 1):
            for z in range(z0, z1 + 1):
                if x in (x0, x1) or z in (z0, z1): self.set(x, y, z, c)
    def disc_z(self, cx, cy, z, r_out, r_in, c):
        for x in range(int(cx - r_out) - 1, int(cx + r_out) + 2):
            for y in range(int(cy - r_out) - 1, int(cy + r_out) + 2):
                d = math.hypot(x + 0.5 - cx, y + 0.5 - cy)
                if r_in <= d <= r_out: self.set(x, y, z, c)
    def ring_y(self, cx, cz, y, r_out, r_in, c):
        for x in range(int(cx - r_out) - 1, int(cx + r_out) + 2):
            for z in range(int(cz - r_out) - 1, int(cz + r_out) + 2):
                d = math.hypot(x + 0.5 - cx, z + 0.5 - cz)
                if r_in <= d <= r_out: self.set(x, y, z, c)
    def blob(self, p, c, thick=1):
        """A thick x thick x thick block starting at p (for lines with a cross-section)."""
        for dx in range(thick):
            for dy in range(thick):
                for dz in range(thick): self.set(p[0] + dx, p[1] + dy, p[2] + dz, c)
    def line(self, p0, p1, c, thick=1):
        """A face-connected line of voxels from p0 to p1 (voxel coordinates, floats allowed).
        Diagonals become staircases: voxels must share faces to hold together when cut."""
        n = int(max(abs(p1[i] - p0[i]) for i in range(3)) * 2) + 1
        prev = None
        for k in range(n + 1):
            t = k / n
            p = tuple(int(math.floor(p0[i] + (p1[i] - p0[i]) * t + 0.5)) for i in range(3))
            if prev is not None:
                q = list(prev)
                for i in range(3):
                    while q[i] != p[i]:
                        q[i] += 1 if p[i] > q[i] else -1
                        self.blob(q, c, thick)
            self.blob(p, c, thick)
            prev = p
    def save(self, path):
        sx, sy, sz = self.size
        # MagicaVoxel: z up; our importer maps vox (x, y, z) -> godot (x, z, sy_vox - 1 - y).
        xyzi = b"".join(struct.pack("<BBBB", x, sz - 1 - z, y, c) for (x, y, z), c in self.cells.items())
        size = struct.pack("<III", sx, sz, sy)
        rgba = b""
        for i in range(1, 256):
            r, g, b = self.palette[i] if i < len(self.palette) else (0, 0, 0)
            rgba += struct.pack("<BBBB", r, g, b, 255)
        rgba += b"\0\0\0\0"
        def chunk(cid, content): return cid + struct.pack("<II", len(content), 0) + content
        children = chunk(b"SIZE", size) + chunk(b"XYZI", struct.pack("<I", len(self.cells)) + xyzi) + chunk(b"RGBA", rgba)
        data = b"VOX " + struct.pack("<I", 150) + b"MAIN" + struct.pack("<II", 0, len(children)) + children
        open(path, "wb").write(data)
        print(f"{os.path.basename(path)}: {sx}x{sy}x{sz}, {len(self.cells)} voxels, {len(self.palette)-1} colours")

def washing_machine():
    m = Model(30, 42, 31)
    body, panel, ring, glass, knob, feet, drum = (m.color(c) for c in [
        (226, 222, 212), (70, 72, 76), (150, 152, 158), (38, 52, 66), (40, 40, 44), (28, 28, 30), (172, 174, 178)])
    m.shell(0, 2, 0, 29, 41, 29, body)
    for fx, fz in [(1, 1), (25, 1), (1, 25), (25, 25)]:
        m.box(fx, 0, fz, fx + 3, 1, fz + 3, feet)
    for x in range(30): m.set(x, 34, 29, panel)                    # seam under the control panel
    for x in range(30): m.set(x, 4, 29, panel)                     # kick plate seam
    m.box(2, 36, 30, 9, 40, 30, body); m.box(3, 37, 30, 8, 37, 30, panel)  # detergent drawer + handle slot
    m.box(12, 38, 30, 16, 39, 30, glass)                           # display
    for i, x in enumerate([12, 14, 16]): m.set(x, 36, 30, panel)   # buttons
    m.disc_z(23.5, 38, 30, 2.4, 0, knob); m.set(23, 38, 30, ring)  # program knob
    m.disc_z(15, 19, 30, 10.6, 8.2, ring)                          # door ring
    m.disc_z(15, 19, 29, 8.2, 0, glass)                            # glass
    m.box(25, 17, 30, 25, 21, 30, ring)                            # door handle
    bracket, motor, winding = (m.color(c) for c in [(118, 120, 124), (58, 60, 64), (184, 106, 52)])
    # Drum: hangs on a shaft from the back wall and touches nothing else.
    for z in range(4, 28):
        m.disc_z(15, 19, z, 10.0, 9.0, drum)
    m.disc_z(15, 19, 3, 10.0, 0, drum)
    for z in (1, 2):
        m.disc_z(15, 19, z, 1.6, 0, bracket)                       # shaft into the back wall
    # Motor under the drum, on two brackets bolted to the floor.
    m.box(17, 4, 9, 25, 7, 20, motor)
    m.box(17, 4, 9, 17, 7, 20, winding); m.box(25, 4, 9, 25, 7, 20, winding)
    m.box(19, 5, 21, 23, 6, 21, motor)                             # pulley end
    m.box(18, 3, 11, 24, 3, 12, bracket); m.box(18, 3, 17, 24, 3, 18, bracket)
    return m

def barrel(colors, bands):
    m = Model(30, 45, 30)
    body = [m.color(c) for c in colors]
    dark = m.color((40, 40, 42))
    def body_color(y):
        for (y0, y1, ci) in bands:
            if y0 <= y <= y1: return body[ci]
        return body[0]
    for y in range(1, 44):
        m.ring_y(15, 15, y, 14, 13.0, body_color(y))
    m.ring_y(15, 15, 0, 14, 0, body[0]); m.ring_y(15, 15, 43, 14, 0, body[0])   # bottom and lid
    for y in (0, 1, 43, 44): m.ring_y(15, 15, y, 15, 13.5, body_color(y))      # rolled rims
    for y in (14, 15, 29, 30): m.ring_y(15, 15, y, 15, 13.5, body_color(y))    # rolling hoops
    m.ring_y(9, 15, 44, 2.2, 0, dark); m.ring_y(21, 15, 44, 1.2, 0, dark)       # bungs
    return m

def ac_unit():
    m = Model(42, 32, 21)
    body, grille, blade, slat, box_c, feet = (m.color(c) for c in [
        (208, 198, 176), (52, 52, 55), (95, 96, 100), (176, 166, 146), (142, 142, 146), (40, 40, 42)])
    bracket, motor, winding, comp, comp_top, pipe, fin, tube = (m.color(c) for c in [
        (118, 120, 124), (64, 66, 70), (184, 106, 52), (34, 58, 44), (48, 76, 58),
        (196, 118, 66), (176, 180, 184), (168, 96, 48)])
    m.shell(0, 2, 0, 39, 31, 19, body)
    cx, cy, r = 14.0, 17.0, 11.0
    for x in range(40):
        for y in range(2, 32):
            d = math.hypot(x + 0.5 - cx, y + 0.5 - cy)
            if d < r: m.clear(x, y, 19)
            if r - 0.2 <= d <= r + 1.2: m.set(x, y, 20, grille)                   # bezel
            if d < r and ((x % 3 == 0) or (y % 3 == 0)): m.set(x, y, 20, grille)    # grille
            if d < 2.5: m.set(x, y, 17, blade)                                       # hub
            if 2.5 <= d < r - 1.5:
                a = math.degrees(math.atan2(y + 0.5 - cy, x + 0.5 - cx)) % 120.0
                if a < 30.0: m.set(x, y, 17, blade)                                  # blades
    # Fan motor right behind the hub, hung from the roof on one bracket.
    for z in range(12, 17):
        m.disc_z(cx, cy, z, 3.4, 0, motor if 13 <= z <= 15 else winding)
    m.box(13, 20, 13, 14, 30, 14, bracket)
    # Condenser coil across the back: aluminium fins threaded with copper tube, on four tabs.
    for x in range(3, 26):
        for y in range(5, 29):
            if x % 2 == 0: m.box(x, y, 2, x, y, 4, fin)
            elif y % 4 == 1: m.box(x, y, 2, x, y, 4, tube)
    for x in (4, 24):
        for y in (5, 28): m.set(x, y, 1, bracket)
    # Compressor on the right, on bracket feet, piped to the coil.
    for y in range(6, 17):
        m.ring_y(32, 10, y, 4.6, 0, comp if y < 15 else comp_top)
    m.box(31, 17, 9, 32, 17, 10, pipe)                                                # terminal / outlet
    m.box(29, 3, 7, 30, 5, 13, bracket); m.box(34, 3, 7, 35, 5, 13, bracket)
    m.box(31, 18, 9, 31, 21, 9, pipe); m.box(26, 21, 9, 31, 21, 9, pipe)
    m.box(26, 21, 4, 26, 21, 9, pipe)                                                 # discharge into the coil
    m.box(26, 9, 6, 28, 9, 6, pipe); m.box(26, 9, 4, 26, 9, 6, pipe)                   # suction line
    for y in range(5, 30, 2): m.box(28, y, 20, 37, y, 20, slat)                      # vents
    m.box(40, 14, 5, 41, 23, 14, box_c); m.box(41, 18, 5, 41, 18, 14, grille)        # service box
    m.box(2, 0, 0, 6, 1, 19, feet); m.box(33, 0, 0, 37, 1, 19, feet)
    return m

def locker():
    m = Model(20, 52, 21)
    body, seam, slat, handle, feet, shelf, door = (m.color(c) for c in [
        (82, 112, 124), (58, 82, 92), (66, 92, 102), (160, 162, 166), (35, 35, 38), (110, 112, 115),
        (84, 114, 126)])
    m.shell(0, 2, 0, 19, 51, 19, body)
    # Door: the front panel inside the frame, its outline, slats and handle (indices 2, 3, 4, 7).
    m.box(1, 3, 19, 18, 50, 19, door)
    for x in range(1, 19): m.set(x, 3, 19, seam); m.set(x, 50, 19, seam)             # door outline
    for y in range(3, 51): m.set(1, y, 19, seam); m.set(18, y, 19, seam)
    for y in list(range(41, 47, 2)) + list(range(8, 14, 2)): m.box(5, y, 20, 14, y, 20, slat)
    m.box(15, 24, 20, 16, 29, 20, handle); m.box(2, 12, 20, 2, 14, 20, handle); m.box(2, 38, 20, 2, 40, 20, handle)
    m.box(1, 40, 1, 18, 40, 18, shelf)                                                 # hat shelf inside
    m.box(1, 0, 1, 3, 1, 3, feet); m.box(16, 0, 1, 18, 1, 3, feet); m.box(1, 0, 16, 3, 1, 18, feet); m.box(16, 0, 16, 18, 1, 18, feet)
    return m

def generator():
    m = Model(30, 26, 20)
    skid, engine, tank, panel, exhaust, cap = (m.color(c) for c in [
        (40, 40, 42), (62, 92, 58), (196, 160, 48), (50, 52, 56), (70, 70, 72), (150, 40, 30)])
    m.box(0, 0, 0, 29, 1, 19, skid)
    m.box(1, 2, 2, 28, 15, 17, engine)                                                 # engine block (index 2)
    m.box(3, 16, 4, 26, 21, 15, tank)
    m.box(20, 22, 8, 22, 22, 10, cap)                                                  # filler cap
    m.box(18, 6, 18, 26, 13, 18, panel)                                                # control panel, front
    m.box(4, 16, 1, 5, 25, 2, exhaust)
    return m

def switch_post():
    m = Model(8, 58, 6)
    base, pole, box = (m.color(c) for c in [(40, 40, 42), (110, 112, 116), (205, 170, 40)])
    m.box(0, 0, 0, 7, 0, 5, base)
    m.box(3, 1, 1, 4, 57, 2, pole)
    m.box(1, 46, 2, 6, 55, 5, box)                                                     # switch box (index 3)
    return m

def lamp_post():
    m = Model(8, 106, 30)
    base, pole, head, bulb = (m.color(c) for c in [(40, 40, 42), (110, 112, 116), (40, 60, 48), (235, 230, 200)])
    m.box(0, 0, 0, 7, 1, 7, base)
    m.box(3, 2, 3, 4, 105, 4, pole)
    m.box(3, 104, 5, 4, 105, 23, pole)                                                 # arm, towards +z
    m.box(1, 100, 22, 6, 103, 29, head)
    m.box(2, 99, 24, 5, 99, 27, bulb)                                                  # bulb (index 4)
    return m

def toolbox():
    m = Model(16, 9, 8)
    red, dark, latch = (m.color(c) for c in [(176, 42, 32), (60, 24, 20), (170, 172, 176)])
    m.box(0, 0, 0, 15, 5, 7, red)
    for x in range(16): m.set(x, 5, 0, dark); m.set(x, 5, 7, dark)                   # lid seam
    m.set(3, 4, 8, latch); m.set(12, 4, 8, latch)
    m.box(4, 6, 3, 4, 8, 4, dark); m.box(11, 6, 3, 11, 8, 4, dark); m.box(4, 8, 3, 11, 8, 4, dark)
    return m

def radio():
    m = Model(14, 9, 6)
    case, grille, dial, knob = (m.color(c) for c in [(120, 84, 52), (52, 44, 36), (214, 200, 150), (30, 30, 30)])
    m.box(0, 0, 0, 13, 7, 5, case)
    for x in range(1, 7):
        for y in range(1, 7):
            if (x + y) % 2 == 0: m.set(x, y, 6, grille)
    m.box(8, 4, 6, 12, 6, 6, dial); m.set(9, 1, 6, knob); m.set(11, 1, 6, knob)
    m.box(2, 8, 2, 11, 8, 3, knob)                                                     # handle
    return m

def cash_box():
    m = Model(12, 6, 9)
    green, dark, lock = (m.color(c) for c in [(46, 84, 56), (26, 44, 30), (196, 170, 90)])
    m.box(0, 0, 0, 11, 5, 8, green)
    for x in range(12): m.set(x, 4, 8, dark)
    m.box(5, 2, 8, 6, 3, 8, lock)
    m.box(4, 6, 3, 7, 6, 5, dark)                                                      # handle
    return m

def gas_can():
    m = Model(16, 20, 8)
    red, cap, handle = (m.color(c) for c in [(176, 36, 28), (40, 40, 40), (150, 28, 22)])
    m.shell(0, 0, 0, 15, 16, 7, red)                                                   # can (index 1)
    m.box(2, 17, 2, 4, 18, 5, cap)                                                     # spout cap
    m.box(8, 17, 3, 13, 17, 4, handle); m.box(8, 18, 3, 13, 18, 4, handle)              # handle
    for y in (4, 10): m.box(1, y, 7, 14, y, 7, handle)                                 # pressed ribs (index 3)
    return m

def ammo_box():
    m = Model(15, 11, 8)
    olive, brass, latch, lid = (m.color(c) for c in [(78, 86, 52), (196, 156, 72), (60, 60, 58), (70, 78, 46)])
    m.shell(0, 0, 0, 14, 9, 7, olive)
    m.box(0, 9, 0, 14, 10, 7, lid)
    for x in range(2, 13, 2):                                                          # rounds (index 2)
        for z in (2, 4):
            m.box(x, 1, z, x, 7, z, brass)
    m.box(6, 6, 7, 8, 8, 7, latch)                                                     # latch
    m.box(4, 11, 3, 10, 11, 4, latch)                                                  # handle
    return m

def gas_cylinder():
    m = Model(20, 76, 20)
    shell, band, valve, foot = (m.color(c) for c in [(196, 128, 44), (60, 60, 64), (150, 150, 155), (40, 40, 42)])
    for y in range(0, 66):
        m.ring_y(10, 10, y, 9.6, 7.9, shell)                                           # wall, 2 voxels (index 1)
    for y in range(66, 70):                                                            # shoulder, narrowing
        r = 9.6 - (y - 65) * 1.6
        m.ring_y(10, 10, y, r, 0, shell)
    m.ring_y(10, 10, 0, 9.6, 0, shell)                                                 # bottom
    for y in (52, 53): m.ring_y(10, 10, y, 9.7, 7.9, band)                             # band
    m.box(8, 70, 8, 11, 73, 11, valve)                                                 # valve
    m.box(6, 74, 9, 13, 75, 10, valve)                                                 # handwheel
    m.ring_y(10, 10, 0, 10.0, 9.0, foot)
    return m

def shelving():
    # Slotless steel shelving: four angle-iron posts and four perforated shelves with folded lips.
    m = Model(50, 92, 25)
    post, sheet, lip, foot = (m.color(c) for c in [(52, 72, 96), (148, 152, 150), (122, 126, 126), (35, 35, 38)])
    for (x, z, dx, dz) in ((0, 0, 1, 1), (49, 0, -1, 1), (0, 24, 1, -1), (49, 24, -1, -1)):
        for i in range(3):                                                             # L profile, legs on the outside
            m.box(x + dx * i, 0, z, x + dx * i, 91, z, post)
            m.box(x, 0, z + dz * i, x, 91, z + dz * i, post)
        m.box(min(x, x + dx * 3), 0, min(z, z + dz * 3), max(x, x + dx * 3), 0, max(z, z + dz * 3), foot)
    for level in (6, 34, 62, 90):
        for x in range(1, 49):                                                         # sheet (index 2)
            for z in range(1, 24):
                hole = 3 <= x <= 46 and 3 <= z <= 21 and (x - 3) % 3 != 0 and (z - 3) % 3 != 0
                if not hole: m.set(x, level, z, sheet)
        m.box(3, level - 2, 0, 46, level, 0, lip); m.box(3, level - 2, 24, 46, level, 24, lip)    # front/back lips
        m.box(0, level - 1, 3, 0, level, 21, lip); m.box(49, level - 1, 3, 49, level, 21, lip)    # side lips
    return m

def chest():
    # A steel trunk; the lid (indices 5 to 7) is its own part and opens upwards on the back edge.
    m = Model(46, 26, 26)
    body, steel, brass, dark, lid, lid_steel, lid_brass = (m.color(c) for c in [
        (38, 60, 84), (150, 150, 154), (186, 150, 72), (34, 34, 36), (40, 63, 88), (146, 146, 150), (182, 146, 70)])
    for y in range(0, 20):                                                             # walls, 2 thick, open top
        for x in range(1, 45):
            for z in range(1, 25):
                if y < 2 or x < 3 or x > 42 or z < 3 or z > 22: m.set(x, y, z, body)
    for y in (8, 9): m.ring(1, y, 1, 44, 24, steel)                                # band
    for (x, z) in ((1, 1), (43, 1), (1, 23), (43, 23)):                                # corner caps
        m.box(x, 0, z, x + 1, 19, z + 1, steel)
    m.box(0, 12, 8, 0, 12, 17, dark); m.box(45, 12, 8, 45, 12, 17, dark)               # side handles
    for x0 in (8, 34): m.box(x0, 15, 25, x0 + 3, 19, 25, brass)                        # hasp plates
    # Lid: top 1 thick, skirt 2 thick.
    for y in range(20, 26):
        for x in range(1, 45):
            for z in range(1, 25):
                if y == 25 or x < 3 or x > 42 or z < 3 or z > 22: m.set(x, y, z, lid)
    m.ring(1, 22, 1, 44, 24, lid_steel)                                           # lid band
    for (x, z) in ((1, 1), (43, 1), (1, 23), (43, 23)): m.box(x, 20, z, x + 1, 25, z + 1, lid_steel)
    for x0 in (8, 34): m.box(x0, 20, 25, x0 + 3, 22, 25, lid_brass)                    # latches
    for x0 in (6, 36): m.box(x0, 18, 0, x0 + 3, 19, 0, dark)                           # hinge knuckles
    return m

def cash_wad():
    m = Model(8, 3, 4)
    note, band, edge = (m.color(c) for c in [(118, 146, 104), (196, 186, 150), (96, 122, 86)])
    m.box(0, 0, 0, 7, 2, 3, note)
    for x in range(8): m.set(x, 1, 0, edge); m.set(x, 1, 3, edge)                      # paper edges
    m.box(3, 0, 0, 4, 2, 3, band)                                                      # paper band
    return m

def pylon():
    # A lattice transmission tower, 200 voxels tall (6 m at 3 cm): four tapering legs on
    # concrete footings, X-braced faces, three crossarms with insulator strings, a pointed top.
    m = Model(96, 200, 48)
    steel, concrete, insulator, dark = (m.color(c) for c in [(150, 156, 160), (156, 152, 144), (110, 64, 36), (60, 62, 66)])
    cx, cz = 47.5, 23.5
    def hw(y):
        return 21 - 13 * (y - 6) / 144 if y <= 150 else 8
    def corner(sx, sz, y):
        return (cx + sx * hw(y) - 0.5, y, cz + sz * hw(y) - 0.5)
    corners = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
    for sx, sz in corners:                                                     # footings
        x, _, z = corner(sx, sz, 6)
        m.box(int(x) - 2, 0, int(z) - 2, int(x) + 3, 5, int(z) + 3, concrete)
    for sx, sz in corners:                                                     # legs
        m.line(corner(sx, sz, 6), corner(sx, sz, 150), steel, 2)
        m.line(corner(sx, sz, 150), corner(sx, sz, 194), steel, 2)
    levels = [6, 28, 48, 66, 82, 96, 110, 122, 136, 150, 165, 180, 194]
    faces = [(corners[i], corners[(i + 1) % 4]) for i in range(4)]
    for i, y in enumerate(levels):
        for a, b in faces:                                                     # struts
            m.line(corner(*a, y), corner(*b, y), steel)
        if i + 1 < len(levels):
            y2 = levels[i + 1]
            for a, b in faces:                                                 # X bracing
                m.line(corner(*a, y), corner(*b, y2), steel)
                m.line(corner(*b, y), corner(*a, y2), steel)
    for y, reach in [(122, 44), (150, 46), (180, 38)]:                         # crossarms
        for side in (-1, 1):
            for sz in (-1, 1):
                z = cz + sz * 8 - 0.5
                root = cx + side * 8 - 0.5
                tip = cx + side * reach - 0.5
                m.line((root, y, z), (tip, y, z), steel)                        # bottom chord
                m.line((root, y + 12, z), (tip, y + 1, z), steel)               # top chord
                steps = int(abs(tip - root) // 8)
                for k in range(steps):                                          # web
                    xa = root + side * 8 * k
                    xb = root + side * 8 * (k + 1)
                    ya = y + 12 - 11 * (8 * k) / abs(tip - root)
                    m.line((xa, ya, z), (xb, y, z), steel)
            m.line((tip, y, cz - 8.5), (tip, y, cz + 7.5), steel)               # tip cross strut
            for k in range(1, 4):
                xk = root + side * (abs(tip - root) * k / 4)
                m.line((xk, y, cz - 8.5), (xk, y, cz + 7.5), steel)
            # Insulator string hanging from the tip.
            ix, iz = int(tip), int(cz)
            m.box(ix, y - 2, iz, ix, y - 1, iz, dark)
            for k in range(4):
                m.box(ix - 1, y - 4 - k * 3, iz - 1, ix + 1, y - 4 - k * 3, iz + 1, insulator)
                m.box(ix, y - 5 - k * 3, iz, ix, y - 3 - k * 3, iz, insulator)
            m.box(ix - 1, y - 16, iz - 1, ix + 1, y - 15, iz + 1, dark)
    for sx, sz in corners:                                                     # pointed top
        m.line(corner(sx, sz, 194), (cx - 0.5, 199, cz - 0.5), steel)
    return m

FENCE_COLORS = [(92, 96, 98), (120, 124, 126), (150, 154, 152), (104, 110, 108), (140, 146, 144), (54, 56, 58), (70, 72, 74)]

def fence_palette(m):
    """Every fence module shares one palette (assemblies use the first module's)."""
    return [m.color(c) for c in FENCE_COLORS]

def chain_link(m, x0, y0, x1, y1, z, c):
    """Diamond mesh in the plane z: two families of 2-thick 45 degree staircases, 8 apart."""
    for x in range(x0, x1 + 1):
        for y in range(y0, y1 + 1):
            if (x + y) % 8 in (0, 1) or (x - y) % 8 in (0, 1): m.set(x, y, z, c)

def fence_post():
    m = Model(6, 112, 6)
    post, rail, mesh, gate, gate_mesh, latch, base = fence_palette(m)
    for y in range(4, 108): m.ring_y(3, 3, y, 3.0, 0.0, post)
    m.box(0, 0, 0, 5, 1, 5, base); m.box(1, 2, 1, 4, 3, 4, base)
    for y in range(108, 112): m.ring_y(3, 3, y, 2.6 - (y - 108) * 0.5, 0.0, rail)
    for y in (24, 58, 96): m.ring_y(3, 3, y, 3.0, 0.0, base)                   # clamp bands
    return m

def fence_panel():
    m = Model(72, 100, 3)
    post, rail, mesh, gate, gate_mesh, latch, base = fence_palette(m)
    for y0 in (0, 48, 96): m.box(0, y0, 0, 71, y0 + 2, 2, rail)                # rails
    m.box(0, 3, 1, 0, 95, 1, rail); m.box(71, 3, 1, 71, 95, 1, rail)          # tension bars
    chain_link(m, 1, 3, 70, 95, 1, mesh)
    return m

def fence_gate():
    m = Model(60, 96, 3)
    post, rail, mesh, gate, gate_mesh, latch, base = fence_palette(m)
    m.box(0, 0, 0, 59, 2, 2, gate); m.box(0, 93, 0, 59, 95, 2, gate)          # frame
    m.box(0, 0, 0, 2, 95, 2, gate); m.box(57, 0, 0, 59, 95, 2, gate)
    m.box(3, 46, 0, 56, 48, 2, gate)
    chain_link(m, 3, 3, 56, 92, 1, gate_mesh)
    m.box(53, 52, 0, 56, 58, 2, latch)                                         # latch box
    return m


def workshop_terminal():
    # A kiosk: cabinet with a door, desk ledge, upright screen housing. The screen (a WorldScreen
    # in world/terminals/workshop_terminal_device.tscn) sits on the back of a shallow recess,
    # x 4-35, y 58-81, front face at z 21, centre about 1.4 m up. Two cabinet doors, each its own
    # part (left: indices 8 to 10, right: 15 to 17), sit on the front of the frame overlapping the
    # opening by a voxel, hinged on their back outer edges so they swing clear; narrow, so they
    # don't sweep into the player standing at the desk. Behind them the mains breaker panel
    # (index 12) with a warning label (index 14). Power comes in through the conduit stub on the
    # right side (index 13).
    m = Model(40, 88, 26)
    body, dark, bezel, steel, stripe, key, back, door, door_trim, handle, inside, breaker, conduit, label, door_r, door_r_trim, handle_r = (m.color(c) for c in [
        (66, 82, 74), (34, 36, 38), (44, 47, 48), (122, 124, 128), (200, 168, 42), (150, 150, 146), (10, 12, 12),
        (70, 87, 79), (40, 50, 46), (150, 152, 156), (52, 56, 56), (170, 176, 180), (24, 24, 26), (214, 180, 40),
        (70, 87, 80), (40, 50, 47), (150, 152, 157)])
    m.box(1, 0, 1, 38, 3, 24, dark)                                                    # plinth
    for x in range(1, 39, 6): m.box(x, 1, 24, x + 2, 2, 24, stripe)                    # warning stripes
    # Cabinet: 2-thick walls around a cavity, a front frame round the door opening.
    m.box(2, 4, 2, 37, 47, 21, body)
    for x in range(4, 36):
        for y in range(6, 46):
            for z in range(4, 22): m.clear(x, y, z)
    m.box(4, 6, 20, 5, 45, 21, body); m.box(34, 6, 20, 35, 45, 21, body)              # frame sides
    m.box(4, 6, 20, 35, 7, 21, body); m.box(4, 44, 20, 35, 45, 21, body)               # frame bottom, top
    m.box(4, 6, 3, 35, 45, 3, inside)                                                  # inner faces
    m.box(4, 5, 4, 35, 5, 19, inside); m.box(4, 46, 4, 35, 46, 19, inside)
    m.box(3, 6, 4, 3, 45, 19, inside); m.box(36, 6, 4, 36, 45, 19, inside)
    for y in range(12, 40, 3): m.box(1, y, 6, 1, y, 17, dark); m.box(38, y, 6, 38, y, 17, dark)   # side vents
    # Doors (parts): on the frame's face, trimmed edges, vent slots, handles by the middle.
    for (x0, x1, fill, trim, grip, hx) in ((5, 19, door, door_trim, handle, 17), (20, 34, door_r, door_r_trim, handle_r, 22)):
        m.box(x0, 7, 22, x1, 44, 22, fill)
        for x in range(x0, x1 + 1): m.set(x, 7, 22, trim); m.set(x, 44, 22, trim)
        for y in range(7, 45): m.set(x0, y, 22, trim); m.set(x1, y, 22, trim)
        for y in range(34, 41, 2): m.box(x0 + 3, y, 22, x1 - 3, y, 22, trim)
        m.box(hx, 22, 23, hx, 29, 23, grip)
    # Inside: the mains breaker panel on the back wall, and the feed from the side inlet.
    # Low on the wall, where it can be seen past the desk ledge from standing height.
    m.box(13, 12, 4, 26, 27, 6, breaker)
    m.box(15, 24, 7, 24, 26, 7, label)                                                 # warning label
    m.box(27, 16, 4, 35, 17, 5, conduit)
    m.box(38, 5, 11, 39, 7, 13, conduit)                                               # inlet stub, right side
    m.box(0, 48, 0, 39, 50, 25, steel)                                                 # desk ledge
    m.box(6, 51, 15, 15, 51, 21, dark)                                                 # keypad
    for kx in range(7, 15, 3):
        for kz in range(16, 21, 2): m.set(kx, 52, kz, key); m.set(kx + 1, 52, kz, key)
    m.box(2, 51, 4, 37, 85, 21, bezel)                                                 # screen housing
    for x in range(4, 36):
        for y in range(58, 82):
            m.clear(x, y, 21); m.set(x, y, 20, back)
    m.box(3, 57, 21, 36, 57, 21, steel); m.box(3, 82, 21, 36, 82, 21, steel)           # bezel rims
    m.box(3, 57, 21, 3, 82, 21, steel); m.box(36, 57, 21, 36, 82, 21, steel)
    m.box(1, 86, 4, 38, 87, 24, body)                                                  # hood
    return m

def junction_box():
    # A small box on the ground joining cables; conduit stubs on both sides and the back at
    # socket height.
    m = Model(12, 10, 8)
    box, lid, conduit = (m.color(c) for c in [(150, 128, 52), (120, 102, 42), (24, 24, 26)])
    m.box(2, 0, 1, 9, 8, 6, box)
    m.box(2, 9, 1, 9, 9, 6, lid)
    m.box(0, 0, 3, 1, 2, 4, conduit); m.box(10, 0, 3, 11, 2, 4, conduit)
    m.box(5, 0, 0, 6, 2, 0, conduit)                                                   # back stub
    return m


def console_post():
    # A slim console beside a machine: a cabinet column with one narrow door (part, indices 7 to
    # 9, hinged on its back left edge), a breaker panel inside, a screen head on top (recess
    # x 2-25, y 57-74, front face at z 19, centre about 1.32 m up) and conduit stubs on both
    # sides at the bottom, so posts can be chained along a cable.
    m = Model(28, 82, 22)
    body, dark, bezel, steel, stripe, back, door, door_trim, handle, inside, breaker, conduit, label = (m.color(c) for c in [
        (66, 82, 74), (34, 36, 38), (44, 47, 48), (122, 124, 128), (200, 168, 42), (10, 12, 12),
        (70, 87, 79), (40, 50, 46), (150, 152, 156), (52, 56, 56), (170, 176, 180), (24, 24, 26), (214, 180, 40)])
    m.box(1, 0, 1, 26, 3, 20, dark)                                                    # plinth
    for x in range(1, 27, 6): m.box(x, 1, 20, x + 2, 2, 20, stripe)
    m.box(3, 4, 3, 24, 47, 18, body)                                                   # column
    for x in range(5, 23):
        for y in range(6, 46):
            for z in range(5, 19): m.clear(x, y, z)
    m.box(5, 6, 17, 6, 45, 18, body); m.box(21, 6, 17, 22, 45, 18, body)              # frame sides
    m.box(5, 6, 17, 22, 7, 18, body); m.box(5, 44, 17, 22, 45, 18, body)               # frame bottom, top
    m.box(5, 6, 4, 22, 45, 4, inside)                                                  # inner faces
    m.box(5, 5, 5, 22, 5, 16, inside); m.box(5, 46, 5, 22, 46, 16, inside)
    m.box(4, 6, 5, 4, 45, 16, inside); m.box(23, 6, 5, 23, 45, 16, inside)
    # Door (part), on the frame's face.
    m.box(6, 7, 19, 21, 44, 19, door)
    for x in range(6, 22): m.set(x, 7, 19, door_trim); m.set(x, 44, 19, door_trim)
    for y in range(7, 45): m.set(6, y, 19, door_trim); m.set(21, y, 19, door_trim)
    for y in range(34, 41, 2): m.box(9, y, 19, 18, y, 19, door_trim)
    m.box(19, 22, 20, 19, 29, 20, handle)
    m.box(9, 12, 5, 18, 25, 7, breaker)                                                # breaker panel, low
    m.box(10, 22, 8, 17, 24, 8, label)
    m.box(1, 5, 9, 2, 7, 11, conduit); m.box(25, 5, 9, 26, 7, 11, conduit)             # conduit stubs
    m.box(1, 48, 4, 26, 79, 19, bezel)                                                 # screen head
    for x in range(2, 26):
        for y in range(57, 75):
            m.clear(x, y, 19); m.set(x, y, 18, back)
    m.box(1, 56, 19, 26, 56, 19, steel); m.box(1, 75, 19, 26, 75, 19, steel)           # bezel rims
    m.box(1, 56, 19, 1, 75, 19, steel); m.box(26, 56, 19, 26, 75, 19, steel)
    m.box(0, 80, 3, 27, 81, 21, body)                                                  # hood
    return m


def fabricator_table():
    # The fabricator: a steel bench (top at 0.82 m) with a build plate in the middle (x 18-41,
    # y 41, z 10-29; the Fabricator scene's origin is its top centre, voxel (30, 42, 20)), four
    # corner posts carrying two rails along z at the top (y 70-72) for the print bridge (a scene
    # node), a shelf low down and conduit stubs at socket height on both sides (power in left,
    # out right).
    m = Model(60, 74, 40)
    frame, top, plate, grid, stripe, black, rail, conduit = (m.color(c) for c in [
        (52, 56, 60), (96, 100, 104), (168, 172, 176), (128, 132, 136), (210, 170, 40), (24, 24, 26),
        (200, 162, 38), (24, 24, 26)])
    for x0 in (2, 55):
        for z0 in (2, 35):
            m.box(x0, 0, z0, x0 + 2, 37, z0 + 2, frame)                               # legs
    m.box(2, 8, 2, 57, 9, 37, frame)                                                   # shelf
    m.box(0, 38, 0, 59, 40, 39, top)                                                   # bench top
    for x in range(0, 60):
        m.set(x, 38, 39, stripe if (x // 3) % 2 == 0 else black)                       # front edge
    m.box(18, 41, 10, 41, 41, 29, plate)                                               # build plate
    for x in range(18, 42, 6): m.box(x, 41, 10, x, 41, 29, grid)
    for z in range(10, 30, 5): m.box(18, 41, z, 41, 41, z, grid)
    for x0 in (2, 55):
        for z0 in (2, 35):
            m.box(x0, 41, z0, x0 + 2, 69, z0 + 2, frame)                              # gantry posts
        m.box(x0, 70, 2, x0 + 2, 72, 37, rail)                                         # rails
    m.box(0, 3, 18, 1, 5, 21, conduit); m.box(58, 3, 18, 59, 5, 21, conduit)           # conduit stubs
    return m


def wide_nozzle():
    # The torch's wide nozzle (1 cm), lying flat along x: brass coupling (x 0), round neck
    # (x 1-5, hollow), then a flat fan widening from 5 to 13 across z, one voxel thick, with the
    # dark slit along its tip (x 21).
    m = Model(22, 7, 15)
    steel, brass, slit = (m.color(c) for c in [(188, 190, 196), (176, 140, 60), (34, 34, 36)])
    cy, cz = 3.5, 7.5
    for x in range(0, 6):
        r_out = 3.4 if x == 0 else 2.6
        for y in range(7):
            for z in range(15):
                d = math.hypot(y + 0.5 - cy, z + 0.5 - cz)
                if 1.3 <= d <= r_out: m.set(x, y, z, brass if x == 0 else steel)
    for x in range(6, 22):
        half = 2.5 + (x - 6) * 4.0 / 15.0
        for z in range(15):
            if abs(z + 0.5 - cz) <= half:
                m.set(x, 3, z, slit if x == 21 else steel)
    return m


def hauler_drone():
    # The hauler drone (2 cm, 20 x 7 x 20, front +z): a yellow body in the middle with a dark top
    # plate, a red light at the front, the blue tractor emitter underneath, skids, and four arms
    # out to rotors at (3, 16) x (3, 16), each in an orange guard ring with a motor hub and a
    # two-blade rotor on top (blade colour = palette index 8, spun by the HaulerDrone scene).
    m = Model(20, 7, 20)
    body, plate, light, emitter, arm, guard, hub, blade = (m.color(c) for c in [
        (214, 168, 38), (44, 46, 50), (210, 40, 30), (70, 170, 230), (60, 62, 66), (220, 110, 30),
        (30, 30, 32), (178, 182, 188)])
    m.box(7, 1, 7, 12, 3, 12, body)
    m.box(7, 4, 7, 12, 4, 12, plate)
    m.box(9, 2, 13, 10, 3, 13, light)
    m.box(9, 0, 9, 10, 0, 10, emitter)
    for x in (7, 12): m.box(x, 0, 6, x, 0, 13, arm)                                    # skids
    for hx, hz in ((3, 3), (16, 3), (3, 16), (16, 16)):
        cx, cz = (7 if hx < 10 else 12), (7 if hz < 10 else 12)
        m.line((cx, 3, cz), (hx, 3, hz), arm)                                          # arm
        m.ring_y(hx + 0.5, hz + 0.5, 3, 3.6, 2.7, guard)                               # guard ring
        m.box(hx, 3, hz, hx, 4, hz, hub)                                               # motor
        for d in (-2, -1, 1, 2): m.set(hx + d, 5, hz, blade)                           # blades
        m.set(hx, 5, hz, hub)
    return m


def pc_case():
    # A tower PC at 1 cm voxels. The left side panel (part, indices: panel colours) sits outside
    # the frame and slides off backwards. Inside: motherboard on the right wall with a CPU
    # cooler and two DIMM sockets, each holding a RAM stick (own part; the preset decides which
    # sticks are there), power supply at the bottom back (copper inside), hard drive in a low
    # front bay. Nothing sits between the sticks and the open side, so they come out freely.
    # Front +Z.
    m = Model(21, 44, 44)
    frame, panel, panel_vent, bezel, button = (m.color(c) for c in [
        (58, 60, 64), (66, 68, 72), (40, 42, 46), (24, 24, 26), (150, 40, 36)])
    pcb, chip, cooler, cooler_fan, ram, ram_chip = (m.color(c) for c in [
        (34, 92, 52), (20, 20, 22), (170, 174, 180), (36, 36, 38), (28, 70, 120), (16, 16, 18)])
    psu, psu_grille, psu_copper, hdd, hdd_label, cable = (m.color(c) for c in [
        (80, 82, 86), (30, 30, 32), (186, 104, 50), (150, 154, 160), (210, 210, 200), (200, 170, 40)])
    # Added later, so last (keeps the older indices): sockets, and the second stick's own
    # colours (each stick is its own part).
    socket, ram_b, ram_b_chip = (m.color(c) for c in [(26, 26, 28), (29, 71, 121), (17, 17, 19)])
    m.shell(1, 0, 0, 20, 43, 43, frame)
    for x in range(2, 20):
        for y in range(1, 43):
            for z in range(1, 43): m.clear(x, y, z)
    for y in range(1, 43):                                                 # open left side
        for z in range(1, 43): m.clear(1, y, z)
    m.box(0, 0, 0, 0, 43, 43, panel)                                         # side panel (part)
    for y in range(8, 36, 3): m.box(0, y, 26, 0, y, 38, panel_vent)
    m.box(1, 0, 43, 20, 43, 43, bezel)                                      # front bezel
    m.box(9, 38, 43, 11, 40, 43, button)
    # Motherboard on the right wall.
    m.box(19, 12, 6, 19, 40, 36, pcb)
    for (y, z) in ((16, 10), (16, 28), (22, 14), (36, 10)): m.box(18, y, z, 18, y + 2, z + 3, chip)
    m.box(14, 27, 18, 18, 34, 25, cooler)                                   # CPU cooler fins
    for y in range(27, 35):
        for z in range(18, 26):
            if (y + z) % 2 == 0: m.set(13, y, z, cooler_fan)
    for (z, board, chips) in ((27, ram, ram_chip), (30, ram_b, ram_b_chip)):  # DIMM sockets, sticks
        m.box(18, 23, z, 18, 38, z + 1, socket)
        m.box(16, 24, z, 17, 37, z + 1, board)                              # RAM stick (part)
        for y in range(25, 37, 3): m.set(16, y, z, chips)
    # Power supply, bottom back, a copper transformer inside.
    m.shell(3, 1, 1, 17, 9, 16, psu)
    for y in range(2, 9):
        for z in range(2, 16):
            if (y + z) % 2 == 0: m.set(3, y, z, psu_grille)
    m.box(8, 2, 6, 12, 7, 10, psu_copper)                                  # on the PSU floor
    # Hard drive in a low front bay, with its cable to the board.
    m.box(5, 12, 31, 15, 14, 42, hdd)                                       # touches the bezel
    m.box(7, 14, 33, 13, 14, 39, hdd_label)
    m.line((10, 9, 16), (10, 20, 16), cable); m.line((10, 20, 16), (18, 20, 16), cable)
    m.line((10, 13, 30), (10, 13, 20), cable); m.line((10, 13, 20), (18, 13, 20), cable)
    return m

def crt_tv():
    # An old CRT television in a wooden cabinet on legs, at 1 cm voxels. The picture tube (glass,
    # the implosion hazard) fills most of it: a curved face behind the front opening, a funnel
    # narrowing to the back and a neck wrapped in the copper deflection yoke. Three vacuum tubes
    # (each its own part: glass and base colours) stand on the chassis. Front +Z.
    m = Model(60, 50, 50)
    wood, wood_dark, back_board, knob, grille = (m.color(c) for c in [
        (122, 78, 44), (86, 52, 28), (70, 58, 46), (30, 26, 22), (150, 132, 104)])
    screen, funnel, neck, yoke, chassis, band = (m.color(c) for c in [
        (46, 58, 54), (40, 42, 44), (120, 130, 128), (184, 102, 46), (110, 112, 116), (92, 94, 98)])
    tube_glass = [(196, 204, 202), (197, 205, 203), (198, 206, 204)]
    tube_base = [(52, 50, 48), (53, 51, 49), (54, 52, 50)]
    for (lx, lz) in ((3, 3), (55, 3), (3, 45), (55, 45)): m.box(lx, 0, lz, lx + 1, 7, lz + 1, wood_dark)
    m.shell(0, 8, 0, 59, 49, 49, wood)
    for x in range(1, 59):                                                  # hollow cabinet
        for y in range(9, 49):
            for z in range(1, 49): m.clear(x, y, z)
    m.box(1, 9, 0, 58, 48, 1, back_board)
    for x in range(10, 50, 4): m.box(x, 24, 0, x + 1, 40, 0, wood_dark)     # back vents
    for x in range(6, 42):                                                  # screen opening
        for y in range(14, 44):
            m.clear(x, y, 49); m.clear(x, y, 48)
    for (ky) in (34, 26): m.disc_z(50, ky, 49, 2.6, 0, knob)
    for y in range(13, 22):
        for x in range(45, 56):
            if (x + y) % 2 == 0: m.set(x, y, 49, grille)
    # Picture tube: face, funnel, neck.
    for z in range(18, 48):
        t = (47 - z) / 29.0                                                 # 0 at the face, 1 at the back
        hx, hy = 17.5 - 12.0 * t, 14.5 - 10.0 * t
        for x in range(int(24 - hx), int(24 + hx) + 1):
            for y in range(int(29 - hy), int(29 + hy) + 1):
                edge = abs(x + 0.5 - 24) > hx - 1.2 or abs(y + 0.5 - 29) > hy - 1.2
                if z >= 46: m.set(x, y, z, screen)
                elif edge: m.set(x, y, z, funnel)
    for x in range(5, 43):                                                  # mounting band: holds the
        for y in range(13, 45):                                             # face to the cabinet front
            if x in (5, 6, 41, 42) or y in (13, 14, 43, 44): m.set(x, y, 48, band)
    for z in range(6, 18): m.disc_z(24, 29, z, 3.2, 0, neck)
    for z in range(13, 19): m.disc_z(24, 29, z, 6.0, 3.3, yoke)
    # Chassis with three vacuum tubes on the right.
    m.box(42, 9, 4, 56, 11, 34, chassis)                                    # on the cabinet floor
    for i, (tx, tz) in enumerate(((47, 9), (52, 17), (46, 25))):
        g, b = m.color(tube_glass[i]), m.color(tube_base[i])
        for y in range(12, 14): m.ring_y(tx, tz, y, 2.2, 0, b)
        for y in range(14, 21): m.ring_y(tx, tz, y, 1.8, 0, g)
    return m

def gas_stove():
    # An old gas stove. Brass gas valve manifold behind the knobs (part), the gas line (hazard
    # part: left in the line, it flares when cut) from the back up to the manifold and on to the
    # burners, cast-iron grates over four burners, and an oven whose door (part) hinges at the
    # bottom; a wire rack inside. Front +Z.
    m = Model(30, 50, 31)
    enamel, enamel_trim, feet, iron, burner = (m.color(c) for c in [
        (226, 220, 204), (60, 60, 62), (36, 36, 38), (44, 42, 40), (70, 66, 62)])
    brass, gas, knob, door, door_trim, window, handle, rack, inside = (m.color(c) for c in [
        (196, 160, 72), (176, 102, 52), (24, 24, 24), (228, 222, 206), (62, 62, 64), (40, 52, 58),
        (170, 172, 176), (120, 122, 126), (44, 40, 38)])
    m.box(1, 0, 1, 2, 1, 2, feet); m.box(27, 0, 1, 28, 1, 2, feet)
    m.box(1, 0, 26, 2, 1, 27, feet); m.box(27, 0, 26, 28, 1, 27, feet)
    m.box(0, 2, 0, 29, 42, 28, enamel)
    for x in range(2, 28):                                                  # oven cavity
        for y in range(5, 31):
            for z in range(2, 29): m.clear(x, y, z)
    m.box(2, 5, 2, 27, 5, 26, inside); m.box(2, 30, 2, 27, 30, 26, inside)
    m.box(2, 5, 2, 27, 30, 2, inside)
    for x in range(3, 27, 2): m.box(x, 16, 3, x, 16, 25, rack)               # wire rack
    m.box(3, 16, 3, 26, 16, 3, rack); m.box(3, 16, 25, 26, 16, 25, rack)
    m.box(0, 43, 0, 29, 49, 2, enamel)                                      # backsplash
    m.box(0, 43, 2, 29, 43, 2, enamel_trim)
    for (bx, bz) in ((7, 9), (22, 9), (7, 21), (22, 21)):                   # burners and grates
        m.ring_y(bx, bz, 43, 3.0, 0, burner)
        m.box(bx - 4, 44, bz, bx + 4, 44, bz, iron); m.box(bx, 44, bz - 4, bx, 44, bz + 4, iron)
        m.box(bx - 4, 44, bz - 4, bx - 4, 44, bz + 4, iron); m.box(bx + 4, 44, bz - 4, bx + 4, 44, bz + 4, iron)
    # Control panel: knobs in front of the brass manifold.
    m.box(0, 34, 28, 29, 41, 28, enamel_trim)
    for kx in (5, 11, 18, 24):
        m.box(kx, 37, 29, kx + 1, 38, 30, knob)
        m.box(kx, 37, 26, kx + 1, 38, 27, brass)                            # valve stem
    m.box(3, 36, 25, 27, 37, 25, brass)                                     # manifold
    # Gas line: in at the back bottom, up the back, into the manifold; feeds to the burners.
    m.box(27, 3, 1, 27, 36, 1, gas); m.box(27, 36, 1, 27, 36, 24, gas)
    for (bx, bz) in ((7, 9), (22, 9), (7, 21), (22, 21)):
        m.box(bx, 39, bz, bx, 42, bz, gas)
    m.box(7, 39, 9, 22, 39, 9, gas); m.box(7, 39, 21, 22, 39, 21, gas); m.box(15, 39, 9, 15, 39, 24, gas)
    m.box(15, 37, 24, 15, 38, 24, gas)
    # Oven door (part) on the front of the frame, hinged along its bottom edge.
    m.box(1, 4, 29, 28, 32, 29, door)
    for x in range(1, 29): m.set(x, 4, 29, door_trim); m.set(x, 32, 29, door_trim)
    for y in range(4, 33): m.set(1, y, 29, door_trim); m.set(28, y, 29, door_trim)
    m.box(8, 13, 29, 21, 25, 29, window)
    m.box(5, 29, 30, 24, 29, 30, handle)
    return m

def fridge():
    # An old fridge. Compressor at the bottom back (same part as the AC unit's), condenser coil
    # across the back (copper tube, same part as the AC unit's), a thermostat inside at the top,
    # glass shelves and a freezer box, and a door (part) that swings on its left edge. Front +Z.
    m = Model(35, 80, 35)
    shell, liner, feet, glass_shelf, freezer, badge = (m.color(c) for c in [
        (230, 226, 210), (238, 238, 232), (36, 36, 38), (180, 200, 200), (176, 180, 184), (190, 160, 80)])
    comp, comp_top, pipe, coil, coil_bar, thermo, thermo_wire = (m.color(c) for c in [
        (34, 58, 44), (48, 76, 58), (196, 118, 66), (168, 96, 48), (52, 52, 54), (120, 120, 124), (186, 104, 50)])
    door, door_liner, gasket, handle = (m.color(c) for c in [
        (232, 228, 212), (236, 236, 228), (40, 40, 42), (176, 178, 182)])
    m.box(2, 0, 4, 4, 1, 6, feet); m.box(30, 0, 4, 32, 1, 6, feet)
    m.box(2, 0, 28, 4, 1, 30, feet); m.box(30, 0, 28, 32, 1, 30, feet)
    m.box(0, 2, 2, 34, 77, 31, shell)
    for x in range(2, 33):                                                  # cabinet
        for y in range(14, 76):
            for z in range(4, 32): m.clear(x, y, z)
    m.box(2, 14, 4, 32, 14, 31, liner); m.box(2, 75, 4, 32, 75, 31, liner)
    m.box(2, 14, 4, 2, 75, 31, liner); m.box(32, 14, 4, 32, 75, 31, liner); m.box(2, 14, 4, 32, 75, 4, liner)
    for y in (30, 46): m.box(3, y, 5, 31, y, 29, glass_shelf)
    m.shell(4, 62, 5, 30, 73, 22, freezer)
    for x in range(5, 30):
        for y in range(63, 73): m.clear(x, y, 22)
    m.box(14, 70, 26, 20, 72, 29, thermo)                                   # thermostat (part)
    m.box(17, 72, 26, 17, 74, 26, thermo_wire)
    # Machine compartment: compressor at the bottom back, in a recess behind the cabinet.
    for x in range(20, 33):
        for y in range(3, 13):
            for z in range(2, 13): m.clear(x, y, z)
    for y in range(3, 12): m.ring_y(26, 7, y, 4.4, 0, comp if y < 10 else comp_top)  # on the floor plate
    m.box(26, 12, 1, 26, 12, 7, pipe); m.box(26, 12, 1, 26, 16, 1, pipe)
    # Condenser coil on the back: copper tube in a serpentine on two steel bars.
    for y in range(16, 72, 4):
        m.box(5, y, 0, 29, y, 0, coil)
        if y + 4 < 72: m.box(5 if (y // 4) % 2 else 29, y, 0, 5 if (y // 4) % 2 else 29, y + 4, 0, coil)
    m.box(4, 16, 0, 4, 71, 1, coil_bar); m.box(30, 16, 0, 30, 71, 1, coil_bar)        # stand-offs
    # Door (part) on the front, hinged on its left edge, with a gasket and door shelves.
    m.box(0, 3, 32, 34, 77, 33, door)
    m.box(2, 5, 31, 32, 75, 31, gasket)
    for x in range(3, 32):
        for y in range(6, 75): m.clear(x, y, 31)
    for y in (20, 36, 52): m.box(4, y, 30, 30, y + 2, 31, door_liner)
    m.box(4, 6, 31, 30, 6, 31, door_liner)
    m.box(30, 40, 34, 31, 54, 34, handle)
    m.box(15, 70, 34, 19, 71, 34, badge)
    return m

def car_battery():
    # A car battery at 1 cm voxels: plastic case and lid with six cell caps, two lead posts, and
    # inside six cells of lead plates standing in acid (the acid is the hazard part). Front +Z.
    m = Model(26, 22, 17)
    case, lid, cap, post, plus, minus = (m.color(c) for c in [
        (30, 30, 32), (40, 40, 44), (60, 60, 64), (140, 142, 146), (170, 40, 36), (36, 60, 140)])
    plate, divider, acid, label = (m.color(c) for c in [(78, 80, 84), (34, 34, 36), (150, 170, 120), (200, 190, 60)])
    m.shell(0, 0, 0, 25, 17, 16, case)
    m.box(0, 17, 0, 25, 18, 16, lid)
    for i in range(6): m.box(2 + i * 4, 19, 7, 3 + i * 4, 19, 9, cap)
    for (px, ring) in ((3, plus), (21, minus)):
        m.box(px, 19, 3, px + 1, 21, 4, post); m.box(px - 1, 19, 2, px + 2, 19, 5, ring)
    for x in range(1, 25):
        for y in range(1, 17):
            for z in range(1, 16):
                if x % 4 == 0: m.set(x, y, z, divider)
                elif z % 3 == 1 and y < 15: m.set(x, y, z, plate)
                else: m.set(x, y, z, acid)
    m.box(6, 6, 16, 19, 11, 16, label)
    return m


def microwave():
    # A microwave oven at 1 cm voxels. Cooking chamber on the left behind a door (part) hinged on
    # its left edge, with a glass turntable; on the right, behind the control panel, the
    # magnetron (part) with its copper antenna through the divider, the transformer (part:
    # steel core, copper winding) and the high-voltage capacitor (hazard part: it zaps when cut).
    # Front +Z.
    m = Model(50, 30, 38)
    shell, liner, divider, feet, panel, button, display = (m.color(c) for c in [
        (236, 236, 232), (210, 212, 214), (200, 202, 204), (30, 30, 32), (34, 34, 36), (150, 150, 150), (60, 140, 90)])
    turntable, spindle, magnetron, fins, antenna, core, winding, capacitor, wire = (m.color(c) for c in [
        (180, 200, 200), (60, 60, 62), (130, 132, 136), (176, 180, 184), (186, 104, 50), (70, 72, 76),
        (184, 100, 46), (190, 190, 196), (200, 170, 40)])
    door, door_trim, window = (m.color(c) for c in [(238, 238, 234), (40, 40, 42), (30, 34, 36)])
    for (fx, fz) in ((2, 2), (46, 2), (2, 32), (46, 32)): m.box(fx, 0, fz, fx + 1, 0, fz + 1, feet)
    m.shell(0, 1, 0, 49, 29, 35, shell)
    for x in range(1, 33):                                                  # chamber opening
        for y in range(2, 29): m.clear(x, y, 35)
    m.box(33, 2, 1, 33, 28, 34, divider)
    m.box(1, 2, 1, 32, 2, 34, liner)                                        # chamber floor
    for y in range(4, 26, 3): m.box(49, y, 8, 49, y, 28, panel)             # side vents
    m.box(34, 2, 35, 48, 28, 35, panel)                                     # control panel
    m.box(36, 22, 36, 46, 25, 36, display)
    for bx in range(36, 47, 4):
        for by in range(6, 20, 4): m.box(bx, by, 36, bx + 1, by + 1, 36, button)
    m.box(16, 3, 17, 17, 4, 18, spindle)                                    # turntable
    m.ring_y(17, 18, 5, 11.0, 0, turntable)
    # Magnetron on the divider, its antenna through into the chamber.
    m.box(34, 16, 15, 42, 25, 26, magnetron)
    for x in range(34, 43, 2): m.box(x, 26, 15, x, 27, 26, fins)
    m.box(31, 20, 19, 33, 21, 21, antenna)
    # Transformer on the floor: steel core, copper winding round its middle.
    m.box(36, 2, 5, 46, 10, 11, core)
    m.box(38, 2, 3, 44, 10, 13, winding)
    # Capacitor against the back wall, wired to the magnetron.
    m.box(37, 12, 1, 46, 14, 5, capacitor)
    m.line((47, 13, 3), (47, 20, 3), wire); m.line((47, 20, 3), (47, 20, 20), wire); m.line((47, 20, 20), (43, 20, 20), wire)
    # Door (part) on the front, hinged on its left edge.
    m.box(0, 1, 36, 33, 29, 36, door)
    for x in range(0, 34): m.set(x, 1, 36, door_trim); m.set(x, 29, 36, door_trim)
    for y in range(1, 30): m.set(0, y, 36, door_trim); m.set(33, y, 36, door_trim)
    m.box(4, 6, 36, 28, 24, 36, window)
    m.box(30, 8, 37, 31, 22, 37, door_trim)                                 # grip
    return m

def vending_machine():
    # A snack and soda vending machine. A glass door (part) hinged on its left edge and locked:
    # cut the brass lock cylinder (part) on the cabinet beside it and it opens. Inside, five
    # trays of spirals; on the right, behind the button panel, the coin mechanism (part, brass),
    # the control board (part) and the coin box (part); below, a compressor and condenser coil
    # (the AC unit's parts). Front +Z.
    m = Model(45, 90, 41)
    cabinet, feet, floor_plate, tray, spiral, motor, panel, button, sign = (m.color(c) for c in [
        (170, 40, 36), (30, 30, 32), (80, 82, 86), (150, 152, 156), (190, 192, 196), (60, 62, 66),
        (36, 36, 40), (220, 200, 60), (240, 240, 240)])
    coin_mech, coin_box, coin_lid, board, chip, lock = (m.color(c) for c in [
        (196, 160, 72), (110, 112, 118), (90, 92, 96), (34, 92, 52), (20, 20, 22), (200, 170, 80)])
    comp, comp_top, pipe, coil, coil_bar = (m.color(c) for c in [
        (34, 58, 44), (48, 76, 58), (196, 118, 66), (168, 96, 48), (52, 52, 54)])
    door_frame, glass = (m.color(c) for c in [(50, 50, 54), (150, 180, 190)])
    for (fx, fz) in ((2, 2), (40, 2), (2, 34), (40, 34)): m.box(fx, 0, fz, fx + 2, 1, fz + 2, feet)
    m.shell(0, 2, 0, 44, 89, 37, cabinet)
    for x in range(1, 31):                                                  # display opening
        for y in range(20, 88): m.clear(x, y, 37)
    m.box(31, 3, 1, 31, 88, 36, cabinet)                                    # partition
    m.box(1, 19, 1, 30, 19, 36, floor_plate)                                # display floor
    m.box(1, 88, 37, 30, 89, 37, sign)
    # Trays of three lanes (centres x 6, 16, 25), each with a motor at the back driving a short
    # spiral; the stock stands in the lane in front of it (z 8 to 33).
    for ty in (28, 40, 52, 64, 76):
        m.box(1, ty, 3, 30, ty, 33, tray)
        for cx in (6, 16, 25):
            m.box(cx - 1, ty + 2, 1, cx + 1, ty + 4, 2, motor)
            prev = (cx, ty + 3, 3)                                          # on the motor's shaft
            for z in range(3, 8):
                a = z * 0.9
                p = (cx + round(2 * math.cos(a)), ty + 3 + round(2 * math.sin(a)), z)
                m.line(prev, p, spiral)
                prev = p
    # Right section: button panel, coin mechanism, control board, coin box.
    m.box(32, 20, 37, 43, 87, 37, panel)
    for bx in range(34, 42, 3):
        for by in range(60, 76, 3): m.set(bx, by, 38, button)
    m.box(36, 48, 30, 41, 56, 36, coin_mech)
    m.box(39, 52, 37, 40, 55, 38, coin_mech)                                # slot faceplate
    m.box(32, 62, 26, 33, 74, 34, board)
    for (by, bz) in ((64, 28), (68, 31), (71, 27)): m.box(34, by, bz, 34, by + 1, bz + 1, chip)
    m.box(34, 6, 24, 42, 14, 36, coin_box)
    m.box(34, 14, 24, 42, 14, 36, coin_lid)
    m.box(32, 44, 38, 33, 48, 39, lock)                                     # lock cylinder
    # Machine compartment: compressor and coil, piped together.
    for y in range(3, 12): m.ring_y(8, 12, y, 4.0, 0, comp if y < 10 else comp_top)
    for y in range(4, 17, 3): m.box(14, y, 1, 29, y, 1, coil)
    for y in range(4, 14, 3): m.set(14 if (y // 3) % 2 else 29, y + 1, 1, coil); m.set(14 if (y // 3) % 2 else 29, y + 2, 1, coil)
    m.box(13, 4, 1, 13, 16, 1, coil_bar); m.box(30, 4, 1, 30, 16, 1, coil_bar)
    m.box(8, 12, 12, 8, 12, 12, pipe); m.line((8, 12, 12), (8, 12, 1), pipe); m.line((8, 12, 1), (13, 12, 1), pipe)
    # Door (part): glass in a frame, over the display opening.
    m.box(0, 3, 38, 31, 88, 39, door_frame)
    m.box(3, 21, 38, 28, 86, 39, glass)
    return m

# Building kit: stairs, catwalks and columns that snap together on one grid (see README, "The
# building kit"). 2 cm voxels; catwalk tiles 1 x 1 m with the deck top on whole metres; a stair
# piece climbs 1 m over 1.5 m (34 degrees) in 5 steps of 20 x 30 cm. Each family shares one model
# size so the presets' origins line up.
KIT_DECK = (150, 154, 152)
KIT_FRAME = (64, 66, 70)
KIT_RAIL = (214, 168, 40)
KIT_TOE = (190, 150, 36)
KIT_COLUMN = (70, 72, 78)
KIT_PLATE = (42, 42, 46)
CATWALK_DECK_TOP = 8            # voxels: the deck's top face, origin height of the tiles

def _grating(x, z, lo, hi):
    """Open grating: 2 x 2 holes on a 3-voxel pitch inside [lo, hi], like the shelving."""
    return lo + 1 <= x <= hi - 1 and lo + 1 <= z <= hi - 1 and (x - lo - 1) % 3 != 0 and (z - lo - 1) % 3 != 0

def catwalk(rails, ladder_gap=False):
    # One 1 x 1 m catwalk tile: grating deck on a channel frame, a post at every corner, and a
    # railing (top rail, mid rail, toe board) along each side in `rails` (-x, +x, -z, +z). Open
    # sides join other tiles or the top of a stair. ladder_gap: a gap in the +Z railing, between
    # posts, where a ladder's top piece meets the deck from outside. Front +Z.
    m = Model(50, 62, 50)
    deck, frame, rail, toe = (m.color(c) for c in [KIT_DECK, KIT_FRAME, KIT_RAIL, KIT_TOE])
    d = CATWALK_DECK_TOP - 1                                                # deck layer
    for (x0, z0, x1, z1) in ((0, 0, 0, 49), (49, 0, 49, 49), (0, 0, 49, 0), (0, 49, 49, 49)):
        m.box(x0, 0, z0, x1, d - 1, z1, frame)                              # channel webs
    m.box(1, 0, 1, 2, 0, 48, frame); m.box(47, 0, 1, 48, 0, 48, frame)      # bottom flanges
    m.box(1, 0, 1, 48, 0, 2, frame); m.box(1, 0, 47, 48, 0, 48, frame)
    m.box(1, 3, 24, 48, d - 1, 25, frame)                                   # cross joist
    for x in range(50):
        for z in range(50):
            if not _grating(x, z, 1, 48): m.set(x, d, z, deck)
    top = CATWALK_DECK_TOP + 51
    for (x, z) in ((0, 0), (48, 0), (0, 48), (48, 48)):
        m.box(x, CATWALK_DECK_TOP, z, x + 1, top + 1, z + 1, rail)          # corner posts
    sides = {'-x': (0, 0, 1, 49), '+x': (48, 0, 49, 49), '-z': (0, 0, 49, 1), '+z': (0, 48, 49, 49)}
    for side in rails:
        x0, z0, x1, z1 = sides[side]
        if side == '+z' and ladder_gap:
            for (a, b) in ((0, 8), (41, 49)):                               # rails either side
                m.box(a, top, z0, b, top + 1, z1, rail)
                m.box(a, CATWALK_DECK_TOP + 25, z0, b, CATWALK_DECK_TOP + 26, z1, rail)
                m.box(max(a, 2), CATWALK_DECK_TOP, 49, min(b, 47), CATWALK_DECK_TOP + 4, 49, toe)
            for gx in (7, 41):                                              # gap posts
                m.box(gx, CATWALK_DECK_TOP, z0, gx + 1, top + 1, z1, rail)
            continue
        m.box(x0, top, z0, x1, top + 1, z1, rail)                           # top rail
        m.box(x0, CATWALK_DECK_TOP + 25, z0, x1, CATWALK_DECK_TOP + 26, z1, rail)
        if side[1] == 'x':
            m.box(x0, CATWALK_DECK_TOP, 24, x1, top, 25, rail)              # middle post
            tx = 0 if side == '-x' else 49
            m.box(tx, CATWALK_DECK_TOP, 2, tx, CATWALK_DECK_TOP + 4, 47, toe)
        else:
            m.box(24, CATWALK_DECK_TOP, z0, 25, top, z1, rail)
            tz = 0 if side == '-z' else 49
            m.box(2, CATWALK_DECK_TOP, tz, 47, CATWALK_DECK_TOP + 4, tz, toe)
    return m

def stairs(kind):
    # One flight piece, 1 m wide, climbing 1 m along +Z over 1.5 m: 5 grating treads (20 cm rise,
    # 30 cm going) on two stringers, with handrails. Pieces stack corner to corner: the next one's
    # origin is 1 m up and 1.5 m along. kind: 'mid' (tiles), 'bottom' (starts on the floor: rail
    # posts at the foot), 'top' (the last tread is a landing lip level with a catwalk deck: the
    # stringers and rails level off) or 'single' (bottom and top in one, for a 1 m climb).
    m = Model(50, 106, 75)
    deck, frame, rail = (m.color(c) for c in [KIT_DECK, KIT_FRAME, KIT_RAIL])
    starts = kind in ('bottom', 'single')
    ends = kind in ('top', 'single')
    def line(z):                                                            # nosing line, voxels
        y = 10 + z * 2.0 / 3.0
        return min(y, 50) if ends else y
    for i in range(1, 6):                                                   # treads
        z0, z1, y = 15 * (i - 1), 15 * i - 1, 10 * i - 1
        for x in range(2, 48):
            for z in range(z0, z1 + 1):
                hole = 4 <= x <= 45 and z0 + 2 <= z <= z1 - 1 and (x - 4) % 3 != 0 and (z - z0 - 2) % 3 != 0
                if not hole: m.set(x, y, z, deck)
        m.box(2, y - 1, z0, 47, y - 1, z0, deck)                            # nosing bar
    for x0 in (0, 48):                                                      # stringers
        for z in range(75):
            top = int(line(z)) - 1
            m.box(x0, max(top - 10, 0), z, x0 + 1, top, z, frame)
    for x0 in (0, 48):                                                      # handrails
        prev = None
        for z in range(75):
            p = (x0, int(line(z)) + 44, z)
            if prev is not None: m.line(prev, p, rail)
            m.box(x0, p[1], z, x0 + 1, p[1] + 1, z, rail)
            prev = p
        for z in (6, 36, 66):                                               # rail posts
            m.box(x0, int(line(z)), z, x0 + 1, int(line(z)) + 44, z + 1, rail)
        if starts:
            m.box(x0, 0, 1, x0 + 1, int(line(1)) + 44, 2, rail)
        if ends:
            m.box(x0, int(line(73)) - 10, 73, x0 + 1, int(line(73)) + 44, 74, rail)
    return m

LADDER_RUNGS = (11, 24, 36, 48)  # per 1 m piece, 2 voxels thick: the top one is level with a landing

def ladder(kind):
    # One ladder piece, 1 m of climb: two rails 0.5 m apart, 4 cm rungs about 25 cm apart (the
    # top one level with the piece's top, so a top piece's last rung is level with the landing),
    # on brackets that stand it 20 cm off the wall (the wall is z = 0; you climb on the +Z side).
    # Pieces stack: the next one's origin is 1 m up. kind: 'mid' (tiles), 'bottom' (feet on the
    # floor), 'top' (the rails go on 1.05 m above the landing as grab handles and bend back over
    # it) or 'single' (bottom and top in one, for a 1 m climb).
    ends = kind in ('top', 'single')
    m = Model(26, 105 if ends else 50, 10)
    rail, rung, bracket = (m.color(c) for c in [KIT_RAIL, KIT_DECK, KIT_FRAME])
    height = 102 if ends else 50
    for x0 in (0, 24):
        m.box(x0, 0, 6, x0 + 1, height - 1, 8, rail)
        m.box(x0, 23, 0, x0 + 1, 25, 5, bracket)                           # standoff bracket
        m.box(max(x0 - 1, 0), 21, 0, min(x0 + 2, 25), 27, 0, bracket)      # wall plate
        if ends:
            m.box(x0, 101, 0, x0 + 1, 102, 8, rail)                         # bend over the landing
            m.box(x0, 46, 0, x0 + 1, 47, 5, bracket)                        # bracket at the landing
        if kind in ('bottom', 'single'):
            m.box(max(x0 - 1, 0), 0, 4, min(x0 + 2, 25), 0, 9, bracket)     # feet
    for y in LADDER_RUNGS:
        m.box(2, y, 7, 23, y + 1, 8, rung)
    return m

def caged_ladder(top):
    # A ladder piece in a safety cage, for tall ladders (start the cage 2 m or more up, on plain
    # pieces). The same ladder as ladder() (centred on x = 24 instead of 13) with a hoop at the
    # bottom of each metre and five straps up the cage. Inside it clears the player's capsule held
    # on the climb line (0.62 m out from the wall) by about 2 cm; it is open towards the wall, so
    # stepping off onto a landing is unhindered. top: the ladder's top piece (rails on above the
    # landing, a hoop at the landing and one at the top).
    m = Model(48, 105 if top else 50, 55)
    rail, rung, bracket, cage = (m.color(c) for c in [KIT_RAIL, KIT_DECK, KIT_FRAME, KIT_RAIL])
    height = 102 if top else 50
    for x0 in (11, 35):
        m.box(x0, 0, 6, x0 + 1, height - 1, 8, rail)
        m.box(x0, 23, 0, x0 + 1, 25, 5, bracket)
        m.box(x0 - 1, 21, 0, x0 + 2, 27, 0, bracket)
        if top:
            m.box(x0, 101, 0, x0 + 1, 102, 8, rail)
            m.box(x0, 46, 0, x0 + 1, 47, 5, bracket)
    for y in LADDER_RUNGS:
        m.box(13, y, 7, 34, y + 1, 8, rung)
    def hoop(y):
        m.box(1, y, 6, 10, y + 1, 7, cage); m.box(37, y, 6, 46, y + 1, 7, cage)      # out from the rails
        m.box(0, y, 6, 1, y + 1, 49, cage); m.box(46, y, 6, 47, y + 1, 49, cage)    # sides
        m.box(5, y, 53, 42, y + 1, 54, cage)                                          # front
        for k in range(5):                                                            # rounded corners
            m.box(1 + k, y, 49 + k, 2 + k, y + 1, 49 + k, cage)
            m.box(45 - k, y, 49 + k, 46 - k, y + 1, 49 + k, cage)
    hoops = (0, 50, 100) if top else (0,)
    for y in hoops: hoop(y)
    strap_top = 101 if top else 49
    for (x0, z0) in ((0, 28), (46, 28), (10, 53), (23, 53), (36, 53)):
        m.box(x0, 0, z0, x0 + 1, strap_top, z0 + 1, cage)
    return m

def column():
    # A 1 m segment of square steel column (8 cm); stacks on a column base.
    m = Model(4, 50, 4)
    m.box(0, 0, 0, 3, 49, 3, m.color(KIT_COLUMN))
    return m

def column_base():
    # The foot of a column: a base plate and 84 cm of column. Base plus whole 1 m segments end
    # 16 cm under a catwalk deck on a whole metre, right under its frame.
    m = Model(10, 42, 10)
    col, plate = m.color(KIT_COLUMN), m.color(KIT_PLATE)
    m.box(0, 0, 0, 9, 0, 9, plate)
    m.box(3, 1, 3, 6, 41, 6, col)
    for (x0, z0, x1, z1) in ((1, 4, 2, 5), (7, 4, 8, 5), (4, 1, 5, 2), (4, 7, 5, 8)):
        m.box(x0, 1, z0, x1, 3, z1, col)                                    # gussets
    return m

# Small scrap: simple, recognizable shapes for junk lying around in numbers (2 cm voxels). Bare
# steel or old paint; weathering (rusty_metal) adds the rust. Solid where a hollow would only
# add collision boxes: the spring and the elbow are solid, with dark colours for the gaps and
# the bore (colour 2, protected from weathering in their presets so it stays dark).
SCRAP_STEEL = (110, 112, 116)
SCRAP_DARK = (40, 40, 42)

def scrap_rod():
    m = Model(1, 1, 30)
    m.box(0, 0, 0, 0, 0, 29, m.color(SCRAP_STEEL))
    return m

def scrap_flat_bar():
    m = Model(3, 1, 26)
    m.box(0, 0, 0, 2, 0, 25, m.color((62, 92, 58)))                                    # old green paint
    return m

def scrap_angle():
    # L profile, legs 4 voxels, lying on its outer corner.
    m = Model(4, 4, 26)
    c = m.color(SCRAP_STEEL)
    m.box(0, 0, 0, 3, 0, 25, c); m.box(0, 0, 0, 0, 3, 25, c)
    return m

def scrap_channel():
    # U profile, open side up.
    m = Model(5, 3, 26)
    c = m.color((52, 72, 96))                                                          # old blue paint
    m.box(0, 0, 0, 4, 0, 25, c); m.box(0, 0, 0, 0, 2, 25, c); m.box(4, 0, 0, 4, 2, 25, c)
    return m

def scrap_spring():
    # A coil spring lying on its side (axis along z): a solid cylinder striped in a helix, the
    # coil bright and the gaps dark, with a dark core showing at the ends.
    m = Model(7, 7, 12)
    coil, gap = m.color((150, 104, 64)), m.color(SCRAP_DARK)
    for z in range(12):
        for x in range(7):
            for y in range(7):
                dx, dy = x - 3, y - 3
                r = math.hypot(dx, dy)
                if r > 3.4: continue
                if r < 1.6 and (z == 0 or z == 11):
                    m.set(x, y, z, gap); continue
                phase = (z + (math.atan2(dy, dx) / math.tau) * 3.0) % 3.0
                m.set(x, y, z, coil if phase < 2.0 else gap)
    return m

def scrap_flange():
    # A pipe flange: a thick disc with a bore and six bolt holes.
    m = Model(13, 2, 13)
    c = m.color(SCRAP_STEEL)
    for x in range(13):
        for z in range(13):
            r = math.hypot(x - 6, z - 6)
            if 2.3 < r <= 6.4: m.box(x, 0, z, x, 1, z, c)
    for k in range(6):
        a = k * math.tau / 6
        m.clear(round(6 + 4.4 * math.cos(a)), 0, round(6 + 4.4 * math.sin(a)))
        m.clear(round(6 + 4.4 * math.cos(a)), 1, round(6 + 4.4 * math.sin(a)))
    return m

def scrap_sheet(kind):
    # A torn-off strip of sheet steel, 1 voxel thick and 12 wide (x): bent in an arc, folded
    # at a right angle, or corrugated.
    if kind == 'curve':
        pts = [(1 + 14 * (1 - math.cos(a)), 14 * math.sin(a)) for a in [i * (math.pi / 2) / 24 for i in range(25)]]
    elif kind == 'fold':
        pts = [(0, 0), (0, 16), (1, 18), (3, 19), (12, 19)]
    else:
        pts = [(2.0 + 2.0 * math.sin(z * math.tau / 8), z) for z in range(0, 33)]
    ys = [p[0] for p in pts]; zs = [p[1] for p in pts]
    m = Model(12, int(max(ys)) + 2, int(max(zs)) + 1)
    c = m.color((148, 152, 150))                                                       # galvanized
    for x in range(12):
        for a, b in zip(pts, pts[1:]):
            m.line((x, a[0], a[1]), (x, b[0], b[1]), c)
    return m

def scrap_elbow():
    # A 90 degree pipe elbow lying flat: solid, the bore dark at both ends.
    R, r = 7.0, 2.5
    path = [(3.0, 0.0 + t) for t in [i * 0.25 for i in range(33)]]                  # along z
    path += [(3.0 + R - R * math.cos(a), 8.0 + R * math.sin(a)) for a in [i * (math.pi / 2) / 40 for i in range(41)]]
    path += [(10.0 + t, 15.0) for t in [i * 0.25 for i in range(33)]]               # along x
    m = Model(19, 6, 19)
    pipe, bore = m.color((115, 76, 51)), m.color(SCRAP_DARK)
    for x in range(19):
        for z in range(19):
            near = min(math.hypot(x + 0.5 - px, z + 0.5 - pz) for px, pz in path)
            for y in range(6):
                d = math.hypot(near, y + 0.5 - 3.0)
                if d <= r: m.set(x, y, z, pipe)
    for (x, y, z) in list(m.cells):
        if (z == 0 or x == 18) and math.hypot((x + 0.5 - 3.0) if z == 0 else (z + 0.5 - 15.0), y + 0.5 - 3.0) < 1.4:
            m.set(x, y, z, bore)
    return m

out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "assets", "voxels", "props")
os.makedirs(out, exist_ok=True)
washing_machine().save(os.path.join(out, "washing_machine.vox"))
barrel([(52, 84, 140)], []).save(os.path.join(out, "barrel_blue.vox"))
barrel([(160, 44, 34), (225, 222, 210)], [(17, 27, 1)]).save(os.path.join(out, "barrel_red.vox"))
ac_unit().save(os.path.join(out, "ac_unit.vox"))
locker().save(os.path.join(out, "locker.vox"))
toolbox().save(os.path.join(out, "toolbox.vox"))
radio().save(os.path.join(out, "radio.vox"))
cash_box().save(os.path.join(out, "cash_box.vox"))
generator().save(os.path.join(out, "generator.vox"))
switch_post().save(os.path.join(out, "switch_post.vox"))
lamp_post().save(os.path.join(out, "lamp_post.vox"))
gas_can().save(os.path.join(out, "gas_can.vox"))
ammo_box().save(os.path.join(out, "ammo_box.vox"))
gas_cylinder().save(os.path.join(out, "gas_cylinder.vox"))
shelving().save(os.path.join(out, "shelving.vox"))
chest().save(os.path.join(out, "chest.vox"))
cash_wad().save(os.path.join(out, "cash_wad.vox"))
workshop_terminal().save(os.path.join(out, "workshop_terminal.vox"))
junction_box().save(os.path.join(out, "junction_box.vox"))
console_post().save(os.path.join(out, "console_post.vox"))
pc_case().save(os.path.join(out, "pc_case.vox"))
crt_tv().save(os.path.join(out, "crt_tv.vox"))
gas_stove().save(os.path.join(out, "gas_stove.vox"))
fridge().save(os.path.join(out, "fridge.vox"))
car_battery().save(os.path.join(out, "car_battery.vox"))
microwave().save(os.path.join(out, "microwave.vox"))
vending_machine().save(os.path.join(out, "vending_machine.vox"))
fabricator_table().save(os.path.join(out, "fabricator_table.vox"))
wide_nozzle().save(os.path.join(out, "wide_nozzle.vox"))
hauler_drone().save(os.path.join(out, "hauler_drone.vox"))
structures = os.path.join(os.path.dirname(os.path.abspath(out)), "structures")
pylon().save(os.path.join(structures, "pylon.vox"))
fence_post().save(os.path.join(structures, "fence_post.vox"))
fence_panel().save(os.path.join(structures, "fence_panel.vox"))
fence_gate().save(os.path.join(structures, "fence_gate.vox"))
for name, rails in (('catwalk_straight', ('-x', '+x')), ('catwalk_end', ('-x', '+x', '+z')),
                    ('catwalk_corner', ('+x', '+z')), ('catwalk_t', ('+z',)), ('catwalk_cross', ())):
    catwalk(rails).save(os.path.join(out, name + ".vox"))
for kind in ('bottom', 'mid', 'top', 'single'):
    stairs(kind).save(os.path.join(out, "stairs_%s.vox" % kind))
column().save(os.path.join(out, "column.vox"))
column_base().save(os.path.join(out, "column_base.vox"))
catwalk(('-x', '+x', '+z'), ladder_gap=True).save(os.path.join(out, "catwalk_ladder.vox"))
for kind in ('bottom', 'mid', 'top', 'single'):
    ladder(kind).save(os.path.join(out, "ladder_%s.vox" % kind))
caged_ladder(False).save(os.path.join(out, "ladder_cage.vox"))
caged_ladder(True).save(os.path.join(out, "ladder_cage_top.vox"))
scrap_rod().save(os.path.join(out, "scrap_rod.vox"))
scrap_flat_bar().save(os.path.join(out, "scrap_flat_bar.vox"))
scrap_angle().save(os.path.join(out, "scrap_angle.vox"))
scrap_channel().save(os.path.join(out, "scrap_channel.vox"))
scrap_spring().save(os.path.join(out, "scrap_spring.vox"))
scrap_flange().save(os.path.join(out, "scrap_flange.vox"))
for kind in ('curve', 'fold', 'corrugated'):
    scrap_sheet(kind).save(os.path.join(out, "scrap_sheet_%s.vox" % kind))
scrap_elbow().save(os.path.join(out, "scrap_elbow.vox"))
