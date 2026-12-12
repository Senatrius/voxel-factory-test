"""Writes the scrap palette: scrap_palette.png (256 x 1, for MagicaVoxel: pixel 0 is colour 1)
and scrap_palette_swatches.png (a labelled sheet). Colours are the ones the placeholder models
use (tools/make_placeholder_props.py), grouped by what they are; each group starts on a new
row of MagicaVoxel's 8-wide palette. Run: python3 make_palette.py"""
from PIL import Image, ImageDraw, ImageFont

GROUPS = [
    ("Painted metal: appliances (enamel)", [
        ("e2ded4", "enamel white (washing machine, stove)"), ("e6e2d2", "enamel white, warm (fridge)"),
        ("ecece8", "enamel white, cool (microwave)"), ("d0c6b0", "cream (AC unit)"),
        ("b0a692", "cream, shade (AC slats)"), ("3c3c3e", "enamel trim, dark"),
    ]),
    ("Painted metal: industrial colours", [
        ("52707c", "locker blue-grey"), ("3a525c", "locker seam"), ("263c54", "chest navy"),
        ("344860", "shelving post blue"), ("42524a", "terminal green-grey"), ("3e5c3a", "generator green"),
        ("223a2c", "compressor green"), ("304c3a", "compressor green, top"),
    ]),
    ("Painted metal: warm and safety colours", [
        ("aa2824", "vending red"), ("b02a20", "toolbox red"), ("b0241c", "fuel can red"),
        ("96281e", "fuel cap red, dark"), ("c4802c", "gas cylinder orange"), ("d6a828", "safety yellow (rails, cage)"),
        ("c8a82a", "caution stripe yellow"), ("968034", "junction box ochre"),
    ]),
    ("Painted metal: olive and dark", [
        ("4e5634", "ammo olive"), ("464e2e", "ammo olive, lid"), ("3a3c40", "dark grey paint (PC frame, motor)"),
        ("424448", "dark grey panel"), ("404246", "kit frame grey"), ("323438", "panel black-grey"),
    ]),
    ("Bare metal: steel and iron", [
        ("1c1c1e", "black steel / feet"), ("28282a", "dark steel (skids, bases)"), ("2c2a28", "cast iron (grates)"),
        ("46484e", "base plate"), ("5c5e62", "steel band, dark"), ("6e7074", "steel (poles, chassis)"),
        ("76787c", "steel brackets"), ("7a7c80", "steel, light"),
    ]),
    ("Bare metal: galvanized, stainless, aluminium", [
        ("949896", "galvanized sheet (shelving)"), ("969a98", "galvanized grating (catwalk)"), ("96969a", "steel bands (chest)"),
        ("969ca0", "lattice steel (pylon)"), ("aaacb0", "bright steel (handles, latches)"), ("b0b4b8", "aluminium fins"),
        ("bec0c4", "chrome wire (spirals)"), ("aab0b4", "breaker grey"),
    ]),
    ("Non-ferrous: copper, brass, lead", [
        ("c47642", "copper pipe"), ("a86030", "copper coil, dark"), ("b86a34", "copper winding"),
        ("ba6832", "copper wire"), ("c4a048", "brass"), ("ba9648", "brass, aged"),
        ("c4aa5a", "brass lock"), ("8c8e92", "lead posts"),
    ]),
    ("Plastic and rubber: dark", [
        ("18181a", "black plastic / conduit"), ("1e1e20", "black plastic (battery, feet)"), ("222224", "black plastic, dark"),
        ("242426", "rubber feet"), ("28282c", "knob black"), ("282a2e", "vent black"),
        ("46484c", "grey plastic"), ("505256", "grey plastic, light (PSU, plate)"),
    ]),
    ("Plastic: light and coloured", [
        ("d2d4d6", "light plastic liner"), ("eeeee8", "fridge liner"), ("225c34", "circuit board green"),
        ("1c4678", "RAM blue"), ("243c8c", "battery blue (minus)"), ("aa2824", "battery red (plus)"),
        ("3c8c5a", "display green"), ("dcc83c", "button yellow"),
    ]),
    ("Glass", [
        ("1e2224", "dark window (microwave)"), ("263442", "dark glass (washer door)"), ("28343a", "oven window"),
        ("2e3a36", "CRT screen"), ("96b4be", "tinted glass (vending door)"), ("b4c8c8", "glass shelf"),
        ("ebe6c8", "lamp bulb"),
    ]),
    ("Wood, paper and other", [
        ("7a4e2c", "wood (TV cabinet)"), ("56341c", "dark wood"), ("785434", "radio case brown"),
        ("463a2e", "back board"), ("6e4024", "ceramic insulator"), ("769268", "banknote green"),
        ("c4ba96", "paper band"), ("d2d2c8", "label cream"),
    ]),
    ("Other", [
        ("9c9890", "concrete"), ("96aa78", "battery acid"), ("f0f0f0", "sign white"), ("c8be3c", "battery label"),
    ]),
]


def rgb(h):
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def main():
    pixels = [(0, 0, 0)] * 256
    index = 0
    layout = []
    for title, colours in GROUPS:
        index = (index + 7) // 8 * 8
        layout.append((title, index))
        for h, _name in colours:
            pixels[index] = rgb(h)
            index += 1
    assert index <= 255
    strip = Image.new("RGB", (256, 1))
    strip.putdata(pixels)
    strip.save("scrap_palette.png")

    font = ImageFont.load_default()
    row_h, sw, width = 22, 18, 760
    rows = sum(1 + len(c) for _t, c in GROUPS)
    sheet = Image.new("RGB", (width, rows * row_h + 20), (34, 34, 36))
    draw = ImageDraw.Draw(sheet)
    y = 10
    for (title, start), (_t, colours) in zip(layout, GROUPS):
        draw.text((10, y + 5), "%s  (colours %d-%d)" % (title, start + 1, start + len(colours)), fill=(230, 200, 120), font=font)
        y += row_h
        for k, (h, name) in enumerate(colours):
            draw.rectangle([20, y + 2, 20 + sw * 3, y + row_h - 3], fill=rgb(h))
            draw.text((90, y + 5), "%3d  #%s  %-3d %-3d %-3d  %s" % (start + k + 1, h, *rgb(h), name), fill=(220, 220, 220), font=font)
            y += row_h
    sheet.save("scrap_palette_swatches.png")
    for title, start in layout:
        print(start + 1, title)


main()
