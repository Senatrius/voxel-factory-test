# Scrap incremental (working title)

First-person incremental game in an abandoned factory: cut voxel junk apart with a blowtorch,
melt the scrap in a crucible, salvage intact parts, buy upgrades, and work towards building
the Machine.

Godot 4.8, Forward+, Jolt Physics, GDScript.

Main scene: `levels/yard/yard.tscn`. WASD move, Shift run, Space jump, hold LMB to cut, hold RMB
to grab and drag (release to drop, release mid-swing to throw, mouse wheel for closer or
further), Tab upgrades, F3 debug overlay, Esc quit. The torch keeps working while you hold
something.

## Project layout

```
addons/vox_importer/   Imports MagicaVoxel .vox files as VoxelModelData (editor plugin).
assets/voxels/         Raw art: props/ (junk, loot) and structures/ (container modules).
voxel/                 The voxel engine: destructible bodies, heat, weathering. Game-agnostic;
                       see voxel/README.md.
game/                  Game rules that are not tied to one scene:
  economy/               Wallet and Upgrades autoloads, upgrade definitions, UpgradeId.
  scrap/                 What scrap is worth: Appraisal, ScrapMaterial, ScrapPart, ScrapPreset.
  spawning/              SpawnTable: weighted random choice of presets.
  gameplay.tscn          The per-level gameplay layer (HUD, shop, overlay, slag, feedback).
  input_actions.gd       Input action names.
data/                  Content, as resources. No code.
  props/                 One ScrapPreset per kind of object (junk, containers, loot).
  materials/  parts/     ScrapMaterial and ScrapPart definitions.
  spawn_tables/          What the junk field drops, what lockers and safes hold.
  weathering/            Weathering styles.
  upgrades.tres          The upgrade catalog (shop order).
player/                Player scene and controller; tools/ holds the torch and grab tool.
world/                 Things in the world, one folder each: crucible/, parts_bin/,
                       junk_field/, slag/, environment/ (sky, light, floor shader).
ui/                    hud/, shop/, debug/, feedback/ (floating world text), theme/.
levels/                Playable levels, one folder each.
tests/                 Headless test suite (see Testing).
tools/                 Scripts outside Godot (ignored by the editor).
```

Scripts sit next to the scene that uses them. Files and folders are `snake_case`, classes
`PascalCase` (the Godot style guide).

## How it fits together

- **Layers.** `voxel/` knows nothing about the game. The game extends its resources:
  `ScrapPreset extends VoxelBodyPreset` (adds price per kg and contents),
  `ScrapMaterial extends VoxelMaterial` (adds a value multiplier), `ScrapPart extends VoxelPart`
  (adds a price and the damage rule). Bodies keep a reference to their preset, shared by every
  piece cut from them, so game code can always find out what a piece came from.
- **Prices** are worked out in one place, `game/scrap/appraisal.gd`: melt value by material,
  part conditions, the "cut free" rule, what the parts bin pays, labels. Everything that pays
  calls `Wallet.earn(base_price)`, which applies the Scrap buyer upgrade; to show a price, use
  `Wallet.sale_price(base_price)`.
- **Upgrades** are data (`data/upgrades.tres`). Code reads an effect with
  `Upgrades.get_value(UpgradeId.SOMETHING, base)` and listens to `Upgrades.changed`.
- **Signals between systems.** The torch only cuts and emits `melted(body, cells, point, normal)`;
  `SlagBeads` turns that into money. Bodies emit `piece_detached`; the feedback layer shows the
  piece's value. Systems in the gameplay layer find the player through `Player.GROUP`.
- **Spawning.** `VoxelBodyPreset.spawn(parent, placement)` creates and places a body; a
  `ScrapPreset` then fills it with something from its `contents` table. `VoxelSpawner` (a scene
  marker), `JunkField` and contents tables all go through it.
- **UI** is built in scenes and styled by the project theme (`ui/theme/game_theme.tres`, set in
  Project Settings > GUI > Theme). Labels pick a style with a theme type variation (`HudMoney`,
  `ShopTitle`, ...), so colours and sizes are changed in one place.

## Adding things

**A new piece of junk.** Model it in MagicaVoxel with flat colours, drop the `.vox` into
`assets/voxels/props/`, then make a `ScrapPreset` in `data/props/`: a `VoxelModelSource` with the
model, a weathering style, density, heat resistance and value per kg. Add it to
`data/spawn_tables/yard_junk.tres` with a weight, or place a `VoxelSpawner` with it in a level.

**Materials and salvageable parts.** Give each material and each part its own palette colours
in the model. In the preset's source, map palette indices to `ScrapMaterial`s (`materials`) and
`ScrapPart`s (`parts`). New materials and parts are resources in `data/materials/` and
`data/parts/`. A part sells once cut free (part voxels at least half the piece) for
`value * integrity²`, and for nothing below `min_integrity`.

**Things to find.** Make a `SpawnTable` in `data/spawn_tables/` and set it as the container
preset's `contents`. Each spawned container rolls once (`empty_chance` for nothing). A found
item is a `ScrapPreset` whose colours all map to one `ScrapPart`.

**An upgrade.** Add an `UpgradeDef` to `data/upgrades.tres` (it shows up in the shop). If code
needs to read it, add its id to `game/economy/upgrade_id.gd` and read it with
`Upgrades.get_value(UpgradeId.NEW_ONE, base)`.

**A level.** New folder in `levels/`. It needs a floor, light, the player (`player/player.tscn`)
and one instance of `game/gameplay.tscn`; then add a crucible, parts bin, junk field and
spawners as wanted.

## Testing

```
godot --headless --path . res://tests/run_tests.tscn             # every test
godot --headless --path . res://tests/run_tests.tscn -- economy  # only some
```

Tests are scenes, so autoloads, physics and the real levels work. Each file in `tests/cases/`
ending in `_test.gd` extends `TestCase` and overrides `run()`. The exit code is the number of
failed checks. Keep `tests/` and `tools/` out of exports (Export > Resources > filters) once
there are export presets.

## Conventions

- Static typing everywhere; typed results (`VoxelBath.Result`, `Appraisal.PartCondition`)
  instead of arrays or dictionaries of mixed values.
- No magic strings for input actions, upgrade ids or groups: `InputActions`, `UpgradeId`,
  `VoxelBody.GROUP`, `Player.GROUP`.
- Numbers players or designers tune are exports or data resources; fixed rules are named
  constants.
- New or changed scenes and resources are saved through the Godot editor before committing
  (Godot 4.8 adds node `unique_id`s and resource UIDs that hand-written files lack).
