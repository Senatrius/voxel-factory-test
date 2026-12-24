"""Draws scrap_palette_swatches.png, the labelled sheet, from data/palette/scrap_palette.tres (the
palette itself; change it there). Run from this folder: python3 make_swatches.py"""
import re
from PIL import Image, ImageDraw, ImageFont

text = open("../../data/palette/scrap_palette.tres").read()
numbers = [float(v) for v in re.search(r"^colors = PackedColorArray\((.*)\)", text, re.M).group(1).split(", ")]
colors = [tuple(round(c * 255) for c in numbers[i * 4:i * 4 + 3]) for i in range(len(numbers) // 4)]
names = re.findall(r'"([^"]*)"', re.search(r"^names = PackedStringArray\((.*)\)", text, re.M).group(1))
groups = [(title, [int(s) for s in slots.split(", ")])
          for title, slots in re.findall(r'title = "([^"]+)"\nslots = PackedInt32Array\(([^)]*)\)', text)]
ROW, COLUMN = 20, 430
rows = [row for title, slots in groups for row in [(title, None)] + [(None, s) for s in slots]]
half = (len(rows) + 1) // 2
sheet = Image.new("RGB", (COLUMN * 2, half * ROW + 20), (34, 34, 36))
draw = ImageDraw.Draw(sheet)
font = ImageFont.load_default()
for k, (title, slot) in enumerate(rows):
    x, y = COLUMN * (k // half) + 10, 10 + (k % half) * ROW
    if title:
        draw.text((x, y + 5), title, fill=(230, 200, 120), font=font)
        continue
    draw.rectangle([x + 8, y + 2, x + 56, y + ROW - 3], fill=colors[slot])
    draw.text((x + 66, y + 5), "%3d  twin %d  #%02x%02x%02x  %s" % (slot, slot + 128, *colors[slot], names[slot]),
              fill=(220, 220, 220), font=font)
sheet.save("scrap_palette_swatches.png")
