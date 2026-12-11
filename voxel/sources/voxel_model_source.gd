@tool
class_name VoxelModelSource
extends VoxelSource
## A single imported .vox model.

@export var model: VoxelModelData
## Palette indices (as in MagicaVoxel) that weathering leaves untouched: glass, rubber, lights.
@export var protected_indices: PackedInt32Array = PackedInt32Array()
## Palette index (as in MagicaVoxel) -> what those voxels are made of. Unlisted: body default.
@export var materials: Dictionary[int, VoxelMaterial] = {}
## Palette index -> part. Give a part's colours their own indices in the model.
@export var parts: Dictionary[int, VoxelPart] = {}


func build_grid() -> VoxelGrid:
	if model == null:
		push_error("VoxelModelSource has no model.")
		return VoxelGrid.new(Vector3i.ONE)
	return VoxelGrid.from_model_data(model)


func get_palette() -> PackedColorArray:
	return model.palette if model != null else PackedColorArray()


func get_protected_indices() -> PackedInt32Array:
	var out := protected_indices.duplicate()
	for index: int in materials:
		var material := materials[index]
		if material != null and not material.rusts and not out.has(index):
			out.append(index)
	return out


func get_material_map() -> Dictionary:
	return materials


func get_part_map() -> Dictionary:
	return parts
