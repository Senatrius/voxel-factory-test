# The palette

Every model is painted with one palette, and each slot means the same thing in all of them.
MagicaVoxel stores a slot number per voxel, not a colour, so what you paint with decides what it
is: slot 49 is copper everywhere.

- `scrap_palette.png`: load it in MagicaVoxel's palette panel (pixel 0 is slot 1).
- `scrap_palette_swatches.png`: every slot with its number, twin, colour and use.
- `data/palette/scrap_palette.tres`: the palette itself. Open it in Godot to change a colour or
  what a group of slots means (material, wear, light), then Project > Tools > Write Palette Image
  For MagicaVoxel. `make_swatches.py` redraws the sheet.

| Slots | What it is |
|---|---|
| 1-6, 9-16, 17-24, 25-30, 91, 105-112 | Painted metal: enamel, industrial colours, warnings, dark; sign white; drum blue, red oxide, teal, container red, hazard black |
| 33-40, 113 | Bare steel and iron |
| 41-44, 48 | Galvanized steel |
| 45, 47 | Bright steel, chrome |
| 93, 94 | Stainless steel |
| 46, 95 | Aluminium |
| 49-52 | Copper |
| 53-55 | Brass |
| 56, 96 | Lead |
| 57-59, 61-72, 90, 114, 115 | Plastic |
| 60, 116 | Rubber |
| 73-79, 117 | Glass |
| 81-83 | Wood |
| 84, 86, 87, 118 | Paper, card |
| 88, 92 | Labels (stay clean) |
| 85 / 89 | Ceramic / concrete |
| 97-104 | Lights: warm strip, cool tube, screen green, amber, red, green LED, blue, furnace orange |
| 7, 8, 31, 32, 80, 119-127 | Free: add them to a group in the .tres when you use them |
| 129-255 | Twins: slot + 128 is the same colour and material again |

## Parts: paint them in the twins

The game finds a part (a door, a lid, a compressor) by its slots, so a part needs slots nothing
else in that model uses. If it looks like nothing around it, any slot will do. If it should look
like the body, paint it in the body's twin: body in 9, door in 137.

You don't have to do that in MagicaVoxel. In Godot, select the preset; in the Voxel Prop panel
pick the region's two corners, pick or make the part, and press "Make the region this part": it
repaints the region in the twins and lists them on the preset.

## Rules

- **Paint clean colours.** The game adds rust, chips and dirt, by material: paint chips and
  rusts, bare steel rusts more, galvanized goes white, copper green, plastic and wood only get
  dirty; glass, labels and lights stay clean. Rust starts in crevices, along the bottom, on
  edges, and where two different surfaces or parts meet in the open. Two paints side by side are
  no seam.
- **Lights** glow. On a machine that runs on power they follow it; on anything else they are
  always on. A piece cut loose goes dark.
- **Voxel size**: 2 cm; small detailed things 1 cm. One model per object, front facing you
  (+Z in Godot).
- **One connected piece**: every voxel touches the rest face to face, or it falls off.
- **A model with another palette**: Project > Tools > Convert Models To Project Palette moves it
  over (nearest colour of the right material) and updates its preset.
