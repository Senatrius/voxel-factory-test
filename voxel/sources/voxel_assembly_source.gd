@tool
class_name VoxelAssemblySource
extends VoxelSource
## Several modules merged into one volume, so the result cuts as a single object.
## All parts must use the same voxel size and palette (the first part's palette is used).

@export var parts: Array[VoxelAssemblyPart] = []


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
