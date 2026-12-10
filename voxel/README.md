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
| `voxel_splitter.gd` | Finds pieces cut loose by an edit (multi-front flood fill, stops when only one front is still growing). |
| `voxel.gdshader` | Vertex colour plus per-voxel brightness noise, so greedy-merged faces still read as voxels. |
| `voxel_spawner.gd` | Editor marker that turns into a VoxelBody at runtime. Draws its bounds in the editor. |
| `sources/` | Where the voxels come from: one .vox model, an assembly of modules, or a procedural hollow box. |

## Collision

Jolt rebuilds a body's compound shape on every shape add or remove, so the number of shape
operations per edit is what costs time, not the number of voxels.

- Anchored (frozen) bodies: one `ConcavePolygonShape3D` per chunk, updated in place with
  `set_faces()`.
- Dynamic bodies: boxes. An edit removes only boxes that changed and adds only new ones.

## Modules

`VoxelAssemblySource` merges several .vox modules (offset in voxels, quarter turns around Y)
into one grid when the body spawns. The modules are for authoring; at runtime the result is one
volume, so cuts go across module seams.

## Known limits

- The split check runs synchronously. When two large halves separate it walks both and
  spikes (about 15 ms for the safe's lid). This is the first thing to move to a GDExtension.
- Every live body keeps a dense grid. Fine for this scene; for a full level, untouched props
  should stay as plain meshes and only become VoxelBodies when the torch touches them.
- Large dynamic bodies have many box shapes, and edits on them get slower as the count grows.
- Material is a single density per body; `VoxelMaterialProfile` is not wired in yet.
