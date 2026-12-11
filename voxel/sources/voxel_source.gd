@tool
@abstract
class_name VoxelSource
extends Resource
## Something that can produce a voxel grid and its palette, for a VoxelBodyPreset.


## Builds a new grid. Called once per spawn, so each body gets its own copy.
@abstract func build_grid() -> VoxelGrid


@abstract func get_palette() -> PackedColorArray


## Palette indices that procedural weathering must leave alone (glass, rubber, lights).
func get_protected_indices() -> PackedInt32Array:
	return PackedInt32Array()


## Palette index -> VoxelMaterial. Unlisted colours use the body's default material.
func get_material_map() -> Dictionary:
	return {}


## Palette index -> VoxelPart. Colours of one part may span several indices.
func get_part_map() -> Dictionary:
	return {}
