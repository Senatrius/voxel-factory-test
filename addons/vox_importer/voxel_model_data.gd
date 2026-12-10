@tool
class_name VoxelModelData extends Resource
@warning_ignore_start("integer_division")

@export var size: Vector3i = Vector3i.ZERO
@export var voxels: PackedByteArray = PackedByteArray()
@export var palette: PackedColorArray = PackedColorArray()
@export var palette_emission: PackedFloat32Array = PackedFloat32Array()
@export var static_mesh: ArrayMesh

func get_voxel_count() -> int:
	return voxels.size() / 4

func get_voxel_position(i: int) -> Vector3i:
	var b := i * 4
	return Vector3i(voxels[b], voxels[b + 1], voxels[b + 2])

func get_palette_index(i: int) -> int:
	return voxels[i * 4 + 3]
