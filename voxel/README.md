# Runtime voxel cutting

Test scene: `scenes/cutting_test.tscn` (main scene). WASD move, Shift run, Space jump,
LMB torch (or throw while holding), E / RMB grab and drop, Tab upgrades, F3 debug overlay,
Esc quit.

## Game loop prototype

- `game/wallet.gd` (autoload `Wallet`): money. Everything pays through `Wallet.earn()`, which
  applies the Scrap buyer upgrade and emits `earned(amount, world_position)` for feedback.
- `game/upgrades.gd` (autoload `Upgrades`) with the catalog in `game/upgrades.tres`. Systems
  read effects with `Upgrades.get_value(id, base)` and listen to `Upgrades.changed`. Add an
  `UpgradeDef` to the catalog and it appears in the shop.
- Value: every `VoxelBody` has `value_per_kg` and `display_name`; pieces inherit them.
- Instant payoff: voxels melted by the torch burst out as slag beads (`world/slag_beads.gd`,
  one MultiMesh) that fly to the player and pay on arrival. A piece shows its value when it
  comes loose; the crucible pays as it melts, with floating "+$" text
  (`world/feedback_layer.gd`). The HUD money counter rolls and pulses.
- Next goal: the HUD always shows the cheapest upgrade and how close you are. The shop
  (`ui/upgrade_menu.gd`) pauses the game.
- Supply: `world/junk_field.gd` keeps small junk (`world/junk/*.tres` presets) around the
  crucible and drops in replacements as it is used up.

## Materials, parts and loot

- Per-voxel data: `VoxelGrid.materials` and `VoxelGrid.parts` hold a slot per cell (0 = none).
  The slots index a `VoxelTags` shared by a body and every piece cut from it, so the arrays
  travel through splits with the cells. Objects without tags keep empty arrays and cost nothing.
- Authoring: on a `VoxelModelSource`, map MagicaVoxel palette indices to a `VoxelMaterial`
  (`materials`) and to a `VoxelPart` (`parts`). Give each part its own colours in the model.
  Tags are read from the source grid before weathering, which recolours but never moves cells.
- `VoxelMaterial`: `value_multiplier` (copper 4x, aluminium 1.8x, stainless 1.5x; rubber,
  plastic and glass 0), `heat_resistance_multiplier` (copper is slower to cut, plastic
  faster), `rusts` (false keeps weathering off it). Torch slag and the crucible pay by the
  material of the voxels that actually melted.
- `VoxelPart`: `value` when whole, `min_integrity`. Price is `value * integrity^2`, and zero
  below `min_integrity`, so careless cuts cost more than the voxels they remove.
- Parts only count once cut free: `VoxelBody.is_salvaged()` needs part voxels to be at least
  half the body. A whole AC unit is not a compressor. The HUD lists what is inside and says
  to cut it free; a freed part shows its name, condition and price when it comes loose.
- Parts bin (`world/parts_bin.tscn`): an open box. Anything loose dropped in sells at once:
  freed parts at their price, everything else at 30% of melt value, so plain scrap still
  belongs in the crucible. Placeholder art, like the crucible.
- Remodeled props: the AC unit has a compressor on bracket feet with copper lines to an
  aluminium/copper condenser coil, and a fan motor on one roof bracket. The washing machine
  has a stainless drum hanging on a shaft from the back wall, and a motor on two floor
  brackets. Cut the brackets, shaft or pipes and the part drops out whole.
- Loot: `VoxelLootTable` on a preset or spawner rolls one item and sets it on the inside
  floor of the container. Lockers (`world/loot/locker_loot.tres`) sometimes hold a toolbox,
  radio or cash box; the safe always holds a radio or cash box. Loot items are bodies that
  are one part in full, so cutting them open damages them.

## Pieces

| File | Role |
| --- | --- |
| `voxel_grid.gd` | Dense grid, 1 byte per cell (palette index, 0 = empty). |
| `voxel_body.gd` | RigidBody3D that owns a grid, split into 16³ chunks. Carving, dirty-chunk rebuilds, mass and center of mass, spawning loose pieces. |
| `voxel_chunk_mesher.gd` | Greedy mesher for one chunk, culled against the whole grid. Visible faces are collected in one pass, so sparse chunks are cheap. |
| `voxel_box_builder.gd` | Greedy box decomposition of a chunk, for dynamic-body collision. |
| `voxel_splitter.gd` | Finds pieces cut loose by an edit (multi-front flood fill, stops when only one front is still growing). Resumable: runs a bit each frame. |
| `voxel_piece_build.gd` | Prepares a loose piece over several frames: copies its cells, builds the new body, pre-meshes the source chunks along the cut. |
| `voxel_budget.gd` | Shared time budget per physics frame for all background split work (default 4 ms). |
| `voxel_heat_field.gd` | Per-voxel heat (0 cold, 1 melting) for one body, stored per hot chunk as a small texture. |
| `voxel.gdshader` | Vertex colour plus per-voxel brightness noise, so greedy-merged faces still read as voxels. Hot chunks add black-body glow. |
| `voxel_spawner.gd` | Editor marker that turns into a VoxelBody at runtime. Draws its bounds in the editor. |
| `sources/` | Where the voxels come from: one .vox model, an assembly of modules, or a procedural hollow box. |

## Rebuild scheduling

- Player edits (torch, `carve_sphere`) rebuild the meshes of touched chunks immediately, so the
  cut is visible that frame. Neighbouring chunks get a mesh-only rebuild (their voxels did not
  change). Box collision of dynamic bodies is queued and rebuilt within `VoxelBudget` a frame
  or two later.
- Crucible melting queues whole chunks for the budget instead: dozens of melts in one chunk
  cost one rebuild.
- Each physics frame a body spends its share of the budget on queued collision first, then
  queued chunks, then split work.

## Collision

Jolt rebuilds a body's compound shape on every shape add or remove, so the number of shape
operations per edit is what costs time, not the number of voxels.

- Anchored (frozen) bodies: one `ConcavePolygonShape3D` per chunk, updated in place with
  `set_faces()`.
- Dynamic bodies: boxes. An edit removes only boxes that changed and adds only new ones.

## Torch and heat

The torch (`player/torch_tool.gd`) never removes voxels directly; it adds heat.

- Power depends on distance: `power_falloff` (a Curve, editable in the inspector) over
  `max_range`. Default: full power to 0.5 m, about 35% at 1 m, nothing at 2 m.
- Heat goes into a short capsule along the flame (`flame_depth`), strongest on its axis and
  fading over `heat_spread_voxels`, so neighbours warm up and the flame burns through plate
  and corrugation fins that run along it.
- Hot voxels absorb heat faster (`VoxelHeatField.PREHEAT_BONUS`). A voxel melts at heat 1.
- `VoxelBody.heat_resistance` scales how hard a body is to cut (thin sheet 1, the safe 2,
  the solid cube 3).
- Heat is stored as (heat, time) per voxel and decays as `h * exp(-cooling_rate * dt)`.
  Nothing runs per frame to cool voxels; the shader uses the same formula with the
  `voxel_time` shader global, so glow fades on the GPU. Chunks that are certainly cold are
  dropped every half second.
- Glow colour is a black-body approximation from 300 K (cold) to 1800 K (melting), visible
  from about 750 K, with brightness following T^4.
- Pieces that come loose keep their heat, so cut edges stay glowing as they fall.

Approximate time to melt the first voxel of the container wall with the defaults:
0.3 s at 0.5 m, 0.45 s at 0.8 m, 0.8 s at 1 m, 1.9 s at 1.3 m, never beyond about 1.5 m.

## Look: weathering and lighting

Model with flat colours; `VoxelWeathering` (`voxel/voxel_weathering.gd`) adds the wear when
the object spawns. Rust only starts where real rust starts:

- **Crevices** (`crevice_bias`): inside corners, gaps, recesses and ground contact, found by
  short rays from each surface voxel; the more nearby solid they hit, the deeper the crevice.
- **Seams** (`seam_bias`): where two colours of your model meet, which is usually where panels,
  doors and trims join.
- **Bottom** (`bottom_bias`) and, weakly, **exposed edges** (`edge_bias`).

From there it runs down as streaks (`drip_length`, `streaks`), with a lighter rust stain below
the rust itself. Noise never creates rust; it only breaks sources into patches (`roughness`,
`rust_scale`). `pitting` adds a few isolated rust pits on clean faces. Patch edges are dithered
per voxel (`feather`). On top: chipped paint on edges, grime low down and in crevices, per-voxel
shade variation, and bare metal inside thick parts so cuts show clean steel.

Colours that must not weather (glass, rubber, lights) go in the model source's
`protected_indices` (MagicaVoxel palette indices). Each weathering resource makes `variants`
looks per model; copies pick one at random. Results are cached, and `JunkField` prepares all
variants while the scene loads (the weathering pass is 60-110 ms per variant for props, about
3.5 s total load in the test scene; baking it at import is the next step).

Two styles live in `world/look/`: `rusty_metal.tres` and `old_appliance.tres`. Use them on a
`VoxelBodyPreset` (`weathering`) or a `VoxelSpawner`.

Lighting is `world/look/factory_environment.tres` (warm low sky, AgX tonemapping, SSAO,
screen-space reflections, glow, volumetric fog) with a low warm sun in the test scene. The
floor uses `world/look/voxel_floor.gdshader`: voxel-sized concrete cells, stains and wet
patches that reflect. On a GTX 1050 Ti, volumetric fog and SSR are the first things to turn
down if the frame rate suffers.

Stand-in props in `assets/voxels/props/` (washing machine, two drums, AC unit, locker) are
ordinary flat-colour `.vox` files, the same as hand-made models would be.

Known cost: weathered surfaces have many colours, so greedy meshing merges fewer faces and
edits are slower than on flat-coloured bodies (about 2 ms per torch tick on the container).
The fix is to keep colours in a per-chunk texture, like heat, and mesh by solid only.
Weathering also remaps palette indices, so `VoxelMaterialProfile` will need an index map.

## Crucible

`world/crucible.tscn` melts loose pieces with the same heat system instead of deleting them.

- The pool is denser than the pieces (`buoyancy`), so they float with their bottom in the melt.
  Buoyancy is computed from the submerged voxels and acts at their center, so pieces settle
  and tilt naturally. Thick liquid damping keeps them from bobbing.
- Submerged voxels heat towards a target that rises with depth, so the bottom melts first and
  the piece shrinks down into the pool. Voxels just above the surface (`wetted_height`) still
  melt, so thin scraps finish.
- Above the surface, radiant heat makes the rest of the piece glow without melting it.
- `heat_resistance` slows all of this, so tough pieces take longer.
- Work is spread over frames (`chunks_per_tick`). Melted mass is added to `VoxelStats`.

With the defaults a cut container panel glows for about 4 s and is gone by about 8 s; the
solid 20 cm cube glows for about 7 s, then sinks into the pool over about 15 s.

## Cutting and splitting

1. `apply_heat()` (or `carve_sphere()` in tests) removes voxels and rebuilds the touched chunks right away, so the cut is
   visible the same frame.
2. The cells next to the cut are queued as seeds for a split check.
3. Background work (search, then piece preparation) runs within `VoxelBudget` each physics
   frame. Small offcuts usually finish inside the carve call; half a container takes a few
   frames, during which it simply stays put.
4. The hand-over moves the prepared piece into the tree and clears its cells from the source.
   Source chunks along the cut were meshed ahead of time, so this step is cheap.

Frozen (anchored) bodies keep every piece that touches their bottom layer (grid y = 0); pieces
that don't, fall. Dynamic bodies keep the largest piece.

You can keep cutting a body while its pieces are being prepared: carves on a piece in
preparation are applied to it at hand-over, and split checks inside it move with it.

## Modules

`VoxelAssemblySource` merges several .vox modules (offset in voxels, quarter turns around Y)
into one grid when the body spawns. The modules are for authoring; at runtime the result is one
volume, so cuts go across module seams.

## Known limits

- Split work is spread over frames, but the total work is the same. Cutting a container in
  half takes roughly 0.3 s of background work on a fast CPU, so the half drops a little later
  on slow machines. Moving the splitter, mesher and box builder to a GDExtension would cut this
  by an order of magnitude.
- The hand-over itself is not budgeted (about 2-3 ms for half a container here).
- Every live body keeps a dense grid. Fine for this scene; for a full level, untouched props
  should stay as plain meshes and only become VoxelBodies when the torch touches them.
- Large dynamic bodies have many box shapes, and edits on them get slower as the count grows.
- Density is still one value per body; materials change value and cutting resistance, not mass.
