# Runtime voxel cutting

Test scene: `scenes/cutting_test.tscn` (main scene). WASD move, Shift run, Space jump,
LMB torch, E / RMB grab and drop, Esc quit. The HUD shows the cost of the last edit.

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
| `voxel.gdshader` | Vertex colour plus per-voxel brightness noise, so greedy-merged faces still read as voxels. |
| `voxel_spawner.gd` | Editor marker that turns into a VoxelBody at runtime. Draws its bounds in the editor. |
| `sources/` | Where the voxels come from: one .vox model, an assembly of modules, or a procedural hollow box. |

## Collision

Jolt rebuilds a body's compound shape on every shape add or remove, so the number of shape
operations per edit is what costs time, not the number of voxels.

- Anchored (frozen) bodies: one `ConcavePolygonShape3D` per chunk, updated in place with
  `set_faces()`.
- Dynamic bodies: boxes. An edit removes only boxes that changed and adds only new ones.

## Cutting and splitting

1. `carve_sphere()` removes voxels and rebuilds the touched chunks right away, so the cut is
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
- Material is a single density per body; `VoxelMaterialProfile` is not wired in yet.
