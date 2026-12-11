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
