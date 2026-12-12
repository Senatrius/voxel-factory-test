# Scrap palette

The colours the placeholder models use, grouped by what they are, for making new models and
redoing the old ones in MagicaVoxel with a consistent look.

- `scrap_palette.png`: 256 x 1 palette strip. In MagicaVoxel's palette panel, load it with the
  palette options (pixel 0 is colour 1). Each group starts on a new row of the 8-wide panel;
  rows past the last group are free for your own colours.
- `scrap_palette_swatches.png`: every colour with its number, hex, RGB and where it is used.
- `make_palette.py`: the source for both files. Change a colour there and run
  `python3 make_palette.py` to write them again.

| Colours | Group |
|---|---|
| 1-6 | Painted metal: appliances (enamel whites, cream) |
| 9-16 | Painted metal: industrial (locker blue-grey, navy, terminal green-grey, greens) |
| 17-24 | Painted metal: warm and safety (reds, orange, safety yellows, ochre) |
| 25-30 | Painted metal: olive and dark greys |
| 33-40 | Bare metal: steel and iron, dark to light |
| 41-48 | Bare metal: galvanized, stainless, aluminium, chrome |
| 49-56 | Copper, brass, lead |
| 57-64 | Plastic and rubber: blacks and greys |
| 65-72 | Plastic: light and coloured (PCB green, RAM blue, display green) |
| 73-79 | Glass (dark windows, tinted, shelf glass, bulb) |
| 81-88 | Wood, paper, ceramic |
| 89-92 | Concrete, acid, sign white, label yellow |

## Rules that matter in the game

**Paint clean colours.** Weathering adds rust, grime, chips and drips when the game loads the
model (styles in `data/weathering/`: `rusty_metal`, `old_appliance`, `light_wear`). Paint the
object as it was new: weathered colours in the model get weathered again.

**A part gets its own colours.** Parts are found by palette index: everything in a part's
colours is that part (`parts` on the preset's model source: palette index to part). So a door, a lid, a compressor or a RAM stick
must use colours nothing else in the model uses, even when it should look the same. Use a
near twin one step off (the placeholders do: locker body `#52707c`, door `#54727e`). Add the
twins in the free rows rather than reusing a body colour.

**Colours pick the material.** `materials` on the model source gives colours a `ScrapMaterial`
(`data/materials/`: aluminium, brass, ceramic, concrete, copper, glass, lead, paper, plastic,
rubber, stainless, wood; unmapped colours are steel). The material sets the price per kg and
how hard it is to cut. Keep each material in its own colours, for example copper wire not in
the same colour as orange paint.

**Keep a few colours untouched by weathering.** `protected_indices` on the model source keeps
colours clean (glass, labels, screens, bulbs).

**Voxel size.** Props are 2 cm voxels; small detailed things (PC case, TV, microwave, car
battery, small items) are 1 cm. One model per object, origin at its minimum corner, front
facing +Z.

**One connected piece.** Every voxel must touch the rest face to face; a loose bit splits off
as its own piece when the object spawns.
