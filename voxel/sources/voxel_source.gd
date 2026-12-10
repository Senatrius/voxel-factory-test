@tool
@abstract
class_name VoxelSource
extends Resource
## Something that can produce a voxel grid and its palette for a VoxelSpawner.


## Builds a new grid. Called once per spawn, so each body gets its own copy.
@abstract func build_grid() -> VoxelGrid


@abstract func get_palette() -> PackedColorArray


## Palette indices that procedural weathering must leave alone (glass, rubber, lights).
func get_protected_indices() -> PackedInt32Array:
	return PackedInt32Array()
