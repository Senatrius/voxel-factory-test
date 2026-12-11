@tool
class_name VoxelAssemblySource
extends VoxelSource
## Several modules merged into one volume, so the result cuts as a single object.
## All parts must use the same voxel size and palette (the first part's palette is used).
## Materials, parts and protected colours map palette indices, as on VoxelModelSource: give a
## module that moves on its own (a gate) its own colours and map them to a VoxelPart.

@export var parts: Array[VoxelAssemblyPart] = []
## Palette indices that weathering leaves untouched.
@export var protected_indices: PackedInt32Array = PackedInt32Array()
## Palette index -> what those voxels are made of. Unlisted: body default.
@export var materials: Dictionary[int, VoxelMaterial] = {}
## Palette index -> part (a VoxelPart, e.g. a gate for a HingedDoorFeature).
@export var part_map: Dictionary[int, VoxelPart] = {}


func build_grid() -> VoxelGrid:
	var bounds_max := Vector3i.ZERO
	for part in parts:
		if part != null and part.model != null:
			bounds_max = bounds_max.max(part.offset + _rotated_size(part))
	var grid := VoxelGrid.new(bounds_max)

	for part in parts:
		if part == null or part.model == null:
			continue
		var data := part.model
		var size := data.size
		for i in data.get_voxel_count():
			var p := _rotate(data.get_voxel_position(i), size, part.quarter_turns_y)
			grid.set_cell(p + part.offset, data.get_palette_index(i))
	return grid


func get_palette() -> PackedColorArray:
	for part in parts:
		if part != null and part.model != null:
			return part.model.palette
	return PackedColorArray()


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
	return part_map


static func _rotated_size(part: VoxelAssemblyPart) -> Vector3i:
	var s := part.model.size
	return Vector3i(s.z, s.y, s.x) if part.quarter_turns_y % 2 == 1 else s


static func _rotate(p: Vector3i, size: Vector3i, turns: int) -> Vector3i:
	match turns % 4:
		1:
			return Vector3i(p.z, p.y, size.x - 1 - p.x)
		2:
			return Vector3i(size.x - 1 - p.x, p.y, size.z - 1 - p.z)
		3:
			return Vector3i(size.z - 1 - p.z, p.y, p.x)
		_:
			return p
