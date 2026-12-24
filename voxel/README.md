# Voxel engine

Destructible voxel bodies: cutting, melting, breaking into pieces, heat glow and procedural
weathering. Everything in `voxel/` is game-agnostic. It knows nothing about money, upgrades or
the player, and nothing in it refers to `game/`, `player/`, `world/` or `ui/`. Games build on it by
extending its resources (see `ScrapMaterial`, `ScrapPart`, `ScrapPreset`) and by reading the
counts bodies keep.

## Layout

| Folder | What is in it |
|---|---|
| `core/` | `VoxelGrid` (dense cells, 1 byte palette index each), `VoxelChunkLayout` (16³ chunk math), `VoxelTags` (per-cell material and part slots), `VoxelBudget` (shared per-frame time budget), `VoxelStats` (timings for the debug overlay). |
| `body/` | `VoxelBody` (the RigidBody3D), `VoxelBodyCollision` (per-chunk shapes), `VoxelSplitter` (finds loose pieces), `VoxelPieceBuild` (prepares a piece over several frames). |
| `meshing/` | `VoxelChunkMesher` (greedy mesher per chunk, merges by shape), `VoxelColors` (colour textures), `VoxelBoxBuilder` (box decomposition for collision). |
| `heat/` | `VoxelHeatField` (per-voxel heat, glow textures), `VoxelBath` (settings for liquid-bath heating, e.g. a crucible). |
| `materials/` | `VoxelPalette` (the project's palette: what each slot means, in `VoxelPaletteGroup`s), `VoxelMaterial` (heat resistance), `VoxelWear` (how a surface ages), `VoxelPart` (a named group of voxels). |
| `sources/` | Where voxels come from: a `.vox` model, an assembly of modules, procedural boxes and cylinders, a face-connected line along points (`VoxelPathSource`, for cables). |
| `spawning/` | `VoxelBodyPreset` (one kind of object) and `VoxelSpawner` (scene marker that becomes a body). |
| `weathering/` | `VoxelWeathering`: rust, grime and chipped paint, applied when an object spawns. |
| `shaders/` | `voxel.gdshader`: colour from the colour textures, per-voxel shade noise, black-body glow from the heat texture. |

## Using it

```gdscript
# From a preset (what spawners, junk fields and spawn tables do):
var body := preset.spawn(parent, Transform3D(basis, position))   # pivot: bottom centre

# Cutting and heating:
body.carve_sphere(world_point, radius)                            # -> removed count
var melted := body.apply_heat(point, direction, depth, gain, delta, radius, spread)
var result := body.apply_bath_heat(chunk_index, bath, delta)      # -> VoxelBath.Result

# What is left:
body.solid_count, body.get_material_count(slot), body.get_part_integrity(slot)
body.piece_detached.connect(func(piece: VoxelBody) -> void: ...)
```

Removed cells keep their entries in `grid.materials` and `grid.parts`, so the indices returned
by `apply_heat` and `apply_bath_heat` can still be looked up (e.g. to price what melted).

## Materials and parts

On a `VoxelModelSource`, map MagicaVoxel palette indices to a `VoxelMaterial` (`materials`) and
to a `VoxelPart` (`parts`). Give each part its own colours in the model. When an object spawns,
`VoxelTags.tag()` reads the source grid and fills `grid.materials` / `grid.parts` with slots
into the body's `VoxelTags`. Weathering recolours cells but never moves them, so the slots stay
valid, and they travel with the cells into pieces. Objects without maps keep empty arrays and
cost nothing extra.

- `VoxelMaterial.heat_resistance_multiplier` scales cutting and melting per voxel.
- A slot's material comes from the project's `VoxelPalette`; the source's own `materials` only
  hold exceptions (null: back to the body's default).
- Bodies count voxels per material and part slot; `get_part_integrity(slot)` is the fraction of
  the part's original voxels still in this body.

## Drawing

- Meshes merge faces by shape alone. Colours are not in the mesh: `VoxelColors` keeps every
  cell's palette index in a 3D texture (one byte per voxel) and the palette in a 256 x 1
  texture, and the shader looks up the voxel behind each pixel. Weathering used to split
  greedy quads at every colour change: the yard went from 453k voxel triangles to 32k, the
  container from 221k to 9k.
- Colours never change after a body is made (removed voxels have no faces), so the textures are
  made once and shared: per weathered variant (every copy spawned from it) and with every piece
  cut from them, which reads at its offset (`color_offset`). No texture work when cutting.
- Each quad carries its centre (`CUSTOM0`); the shader pulls colour lookups a hair towards it,
  so pixels on a quad's very edge never read the empty voxel beyond.
- Render groups: a body with fewer than `VoxelBody.render_group_min_chunks` chunks (48) draws
  as one mesh; bigger bodies draw 2 x 2 x 2 chunks as one mesh (the container is 49 meshes
  instead of 201), so an edit re-joins only part of them. Chunk meshes are kept, and a changed
  group is re-joined from them (array appends, no meshing). Hot chunks draw on their own with
  their heat material and rejoin their group when cold, so torch work rarely re-joins groups.
- Distance detail (`VoxelBodyLod`): bodies whose longest side is under 0.6 m swap to a box in
  their average colour at 70 x their size (a tin can at 8 m, a toolbox at 28 m), and disappear
  at 400 x their size (48 m and 160 m), fading over 15% of the distance. Boxes cast no shadow;
  bodies under 10 cm never do. Godot visibility ranges do the switching, so it costs no CPU.
- Meshes are triangle soups (no index array), so joining is a plain append; frozen bodies use
  the same triangles as their trimesh collision.

## Rebuild scheduling

- Player edits (`carve_sphere`, `apply_heat`) rebuild the meshes of touched chunks immediately,
  so the cut is visible that frame. Neighbouring chunks get a mesh-only rebuild (their voxels
  did not change). Box collision of dynamic bodies is queued and rebuilt within `VoxelBudget` a
  frame or two later.
- Bath melting queues whole chunks for the budget instead: dozens of melts in one chunk cost
  one rebuild.
- Each physics frame a body spends its share of the budget on queued collision first, then
  queued chunks, then split work.

## Collision

Jolt rebuilds a body's compound shape on every shape add or remove, so the number of shape
operations per edit is what costs time, not the number of voxels (`VoxelBodyCollision`).

- Anchored (frozen) bodies: one `ConcavePolygonShape3D` per chunk, updated in place with
  `set_faces()`. Many changes at once take the body out of the physics space and back. The
  faces are the chunk's mesh (in voxel units, scaled by the shape owner's transform), which is
  merged by shape: when it was split by colour, weathered props had 5 to 25 times more
  triangles and the player's movement near them cost several ms a tick.
- Dynamic bodies: boxes. An edit removes only boxes that changed and adds only new ones.
- `collision_cell` (preset and body, 1, 2 or 4): collide as if built from blocks of that many
  voxels, a block being solid if any voxel in it is. For lattices and mesh, where exact
  collision is thousands of tiny boxes or triangles: the chain-link fence goes from 26k
  triangles to 600 (player movement along it from up to 5.7 ms a tick to 0.3), the pylon cut
  loose from 2430 boxes to 1170. Collision is then up to a block coarser than what is drawn;
  rendering and cutting stay exact, and pieces keep their source's setting. Block counts are
  kept per edit (`coarse` is the count per block) and per piece (counted while it is prepared).
- `collision_pave` (preset and body): collide with holes up to `VoxelPaver.MAX_GAP` (2) cells
  across filled, for grating, perforated sheet and anything stood or set on. Works on the
  collision grid (the voxels, or the blocks with `collision_cell` > 1). Edits re-pave only near
  the changed cells; `get_paved_grid()` returns the paved grid (read only).
- A body's first build adds its shapes outside the physics space, so Jolt builds its compound
  shape once.
- Mesh quads overlap their neighbours by 0.002 voxels (`VoxelChunkMesher.QUAD_OVERLAP`).
  Greedy quads meet mid-edge (T-junctions) and along shared edges, where rounding left hairline
  gaps that rays slipped through (the trimesh above is built from the mesh) and that could
  show as sparkles or light leaks. The overlap is far below a pixel.
- Bodies whose smallest side is under 25 cm (`VoxelBody.continuous_cd_below`) use continuous
  collision detection, so small things rattling in a container or flying off a blast don't
  sink into or pass through thin walls.

## Cutting and splitting

1. An edit removes voxels and rebuilds the touched chunks.
2. The cells next to the removal are queued as seeds for a split check.
3. Background work (search, then piece preparation) runs within `VoxelBudget` each rendered
   frame (physics steps run to catch up after a slow frame share it). Small offcuts usually finish inside the edit call; half a container takes a few
   frames, during which it simply stays put.
4. The hand-over moves the prepared piece into the tree and clears its cells from the source.
   Source chunks along the cut were meshed ahead of time, so this step is cheap.

Frozen (anchored) bodies keep every piece that touches their bottom layer (grid y = 0), or one
of their `pinned_cells` when they have any (a cable held at both ends); pieces that don't,
fall. Dynamic bodies keep the largest piece. You can keep cutting a body while its
pieces are being prepared: removals inside a piece in preparation are applied to it at
hand-over, and split checks inside it move with it. `VoxelBody.validate()` checks the
bookkeeping against the grid (used by the tests).

Native module: `VoxelNativeBridge.get_native()` is the C++ `VoxelNative` object when
`voxel/native/voxel_native.gdextension` loaded (source in `res://native`), else null. The
mesher, box builder, paver, splitter, heat field, piece build, cell counting and the voxel ray
walk call it first
and fall back to their GDScript, which stays the reference (`tests/cases/native_test.gd`).
`VoxelProfile` (off by default) sums time per named section of voxel work, for benchmarks.

Several edits on one body in a tick (a strip of flames): `begin_edits()` ... `end_edits()`
around them, and the chunk rebuilds, split work and mass update run once for the lot.

Also on `VoxelBody`: the `voxels_removed(cells)` signal after every removal (cut, melt, blast);
`collision_detail` / `request_detailed_collision(seconds)` / `is_collision_detailed()` (moving
bodies collide as one simple shape unless asked; see VoxelBodyCollision); `raycast_voxels(from,
to)` and `VoxelRaycast.cast(space, from, to, mask, exclude)` (rays that see voxels, whatever a
body collides as: use these for tools, never a plain physics ray against voxel bodies);
`has_solid_near(point, radius)`; `shape_changed(lo, hi)`,
the box of cells any change to the solid voxels touched (removal, a
piece broken or split off, `absorb`), for keeping something worked out from the grid up to date
over just that part; `editing` just before an edit;
`apply_heat_sphere(point, radius, amount)` for blasts and fires; `carve_spheres(spheres)` for many holes
as one edit; `shatter(...)` breaks brittle materials into chunks over the next frames (`VoxelShatter`); `split_off(cells)` moves cells into a new body at once even though they are
attached (a door taken out of its cabinet at spawn); `cells_connected(a, b)` flood-fills between
two cells (cheap on thin bodies like cables); `cell_at(world_point)`.

## Heat

- Heat is 0 (cold) to 1 (melting), stored per voxel as (heat, time) and decaying as
  `h * exp(-cooling_rate * dt)`. Nothing runs per frame to cool voxels; the shader uses the same
  formula with the `voxel_time` shader global, so glow fades on the GPU. Chunks that are
  certainly cold are dropped every half second.
- `apply_heat` heats a short capsule along a flame, strongest on its axis and fading over
  `spread`, so neighbours warm up and the flame burns through plate and fins that run along
  it. Hot voxels absorb heat faster (`PREHEAT_BONUS`).
- `apply_bath_heat` moves each voxel's heat towards a target set by its height relative to the
  bath surface (see `VoxelBath`).
- `heat_resistance` (per body) and `heat_resistance_multiplier` (per material) slow both.
- `get_part_bounds()` gives each part's voxels as a box in the body's space (cached until the
  body changes), for tools that show parts inside things.
- `indestructible` bodies (set on the preset) ignore all of it: `apply_heat`, `apply_heat_sphere`,
  `apply_bath_heat` and `carve_sphere` do nothing to them. For fixtures a game can't lose.
- `VoxelHeatField.get_chunk_peak(ci)` is the heat of the hottest voxel in a chunk (tracked as
  voxels are heated, decaying the same way): a cheap way to ask "how hot is this part".
- Glow colour is a black-body approximation from 300 K (cold) to 1800 K (melting), visible
  from about 750 K, with brightness following T^4. Pieces keep their heat when they come loose.

## Weathering

Structures are assemblies of modules (`VoxelAssemblySource`): one grid, so cuts cross module
seams and the whole thing moves as one body when cut loose. The assembly maps palette indices
to materials and parts like a model source; a module that moves on its own (a gate) gets its
own colours mapped to a part, which a feature splits off (`HingedDoorFeature`).

Model with flat colours; `VoxelWeathering` adds the wear when the object spawns. Rust only
starts where real rust starts:

- **Crevices** (`crevice_bias`): inside corners, gaps, recesses and ground contact, found by
  short rays from each surface voxel.
- **Seams** (`seam_bias`): where two colours of the model meet (panels, doors, trims).
- **Bottom** (`bottom_bias`) and, weakly, **exposed edges** (`edge_bias`).

From there it runs down as streaks (`drip_length`, `streaks`), with a lighter stain below. Noise
never creates rust; it only breaks sources into patches (`roughness`, `rust_scale`). `pitting`
adds isolated pits; patch edges are dithered per voxel (`feather`). On top: chipped paint on
edges, grime low down and in crevices, shade variation, and bare metal inside thick parts so
cuts show clean steel.

What wear does depends on the slot's `VoxelWear`: paint chips and shows bare metal in cuts, and
rusts; other materials keep their colour all through, may corrode in their own way (`patina`:
green copper, white zinc) and take rust stains and grime to their own degree. Groups marked
`clean` (glass, labels, lights) and the source's `protected_indices` are left alone. A seam is
where two surfaces (palette groups or parts) meet and both are open on the same side: two paints
next to each other, or what lies behind a thin panel, are none. Each weathering resource makes `variants` looks per model; copies pick one at
random.

### Lights

A palette group's `glow` travels in the colours' alpha (1 + glow; `VoxelSource.add_glow`) through
weathering and bakes into the palette texture. `VoxelBody.set_lit(false)` swaps to an unlit copy
of the material. Pieces cut loose start unlit; parts taken off whole (`split_off`) keep theirs.

### Baking and spawn templates

Weathering is slow (60-110 ms per variant for props, 1 s for the container), so it is baked:
`VoxelBodyPreset.bake()` saves every variant to `res://baked/<preset path>.weathering.res`
(`VoxelWeatheringBake`, compressed; all props together are under 1 MB). The game loads bakes
instead of weathering.

- Each bake stores a fingerprint (`VoxelWeathering.fingerprint()`): the weathering settings,
  `VoxelWeathering.VERSION`, and the model's voxels, palette and protected colours. Running
  the game from the editor re-bakes any preset whose bake is missing or out of date, and saves
  it; an exported game uses bakes as they are (and weathers at runtime, with a warning, if one
  is missing). Bump `VERSION` when changing `weather()`.
- Project > Tools > Bake Voxel Weathering (addon `voxel_tools`) bakes everything, e.g. before
  an export. From the command line: `godot --headless --path . res://voxel/tools/bake_weathering.tscn`.
- Commit `baked/` with the presets.

Each variant becomes a `VoxelSpawnTemplate` the first time it is needed (`prewarm()` does all
of them while loading): the weathered grid, materials and parts, colour textures, and, filled
by the first copy, its voxel counts, chunk meshes and collision boxes. Later copies copy arrays
and share the finished meshes until they are cut (an edit always gives a body new meshes). A
body's first build also adds all its collision shapes outside the physics space, so Jolt builds
its compound shape once. Spawning an oil drum went from about 10 ms to 1 ms; the yard from
about 3.9 s of loading to 0.85 s.

## Modules

`VoxelAssemblySource` merges several .vox modules (offset in voxels, quarter turns around Y)
into one grid when the body spawns. The modules are for authoring; at runtime the result is one
volume, so cuts go across module seams.

## Known limits

- Split work is spread over frames, but the total work is the same. Cutting a container in half
  takes roughly 0.3 s of background work on a fast CPU, so the half drops a little later on slow
  machines. Moving the splitter, mesher and box builder to a GDExtension would cut this by an
  order of magnitude.
- The hand-over itself is not budgeted (about 2-3 ms for half a container here).
- Every live body keeps a dense grid. For a full level, untouched props should stay plain meshes
  and only become VoxelBodies when the torch touches them.
- Perforated sheet makes many boxes too: a loose 1 m perforated shelf is about 125.
- Large dynamic bodies have many box shapes, and edits on them get slower as the count grows.
- The colour texture is one 3D texture per grid; GPUs allow at least 2048 voxels per side
  (41 m at 2 cm), far beyond what a dense grid can hold anyway.
- Density is one value per body; materials change cutting resistance (and, in the game, value),
  not mass.
