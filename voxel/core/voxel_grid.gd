@tool
class_name VoxelGrid
extends RefCounted
## Dense voxel volume. One byte per cell holding a palette index, 0 = empty.
## Layout is x-fastest: index = x + y * size.x + z * size.x * size.y.

const EMPTY := 0

var size: Vector3i
var cells: PackedByteArray
## Optional per-cell material and part slots (see VoxelTags). Empty when the object has none.
var materials := PackedByteArray()
var parts := PackedByteArray()
var stride_y: int
var stride_z: int


func _init(p_size: Vector3i = Vector3i.ONE) -> void:
	size = p_size.max(Vector3i.ONE)
	stride_y = size.x
	stride_z = size.x * size.y
	cells = PackedByteArray()
	cells.resize(size.x * size.y * size.z)


func get_volume() -> int:
	return cells.size()


func index_of(p: Vector3i) -> int:
	return p.x + p.y * stride_y + p.z * stride_z


@warning_ignore("integer_division")
func position_of(index: int) -> Vector3i:
	var z := index / stride_z
	var rem := index - z * stride_z
	var y := rem / stride_y
	return Vector3i(rem - y * stride_y, y, z)


func is_inside(p: Vector3i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.z >= 0 and p.x < size.x and p.y < size.y and p.z < size.z


func get_cell(p: Vector3i) -> int:
	if not is_inside(p):
		return EMPTY
	return cells[index_of(p)]


func set_cell(p: Vector3i, value: int) -> void:
	if is_inside(p):
		cells[index_of(p)] = value


func has_tags() -> bool:
	return not materials.is_empty()


func count_solid() -> int:
	return cells.size() - cells.count(EMPTY)


## Builds a grid from an imported VoxelModelData (sparse XYZI list).
static func from_model_data(data: VoxelModelData) -> VoxelGrid:
	var grid := VoxelGrid.new(data.size)
	# Four bytes per voxel: x, y, z, palette index.
	var voxels := data.voxels
	var out := grid.cells
	for i in range(0, voxels.size(), 4):
		out[voxels[i] + voxels[i + 1] * grid.stride_y + voxels[i + 2] * grid.stride_z] = voxels[i + 3]
	grid.cells = out
	return grid
