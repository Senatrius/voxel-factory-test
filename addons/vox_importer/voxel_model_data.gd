@tool
class_name VoxelModelData extends Resource
@warning_ignore_start("integer_division")

@export var size: Vector3i = Vector3i.ZERO
@export var voxels: PackedByteArray = PackedByteArray()
@export var palette: PackedColorArray = PackedColorArray()
@export var palette_emission: PackedFloat32Array = PackedFloat32Array()
@export var static_mesh: ArrayMesh

## The palette slots the model uses, in order.
func get_used_slots() -> PackedInt32Array:
	var seen := PackedByteArray()
	seen.resize(256)
	for i in range(3, voxels.size(), 4):
		seen[voxels[i]] = 1
	var out := PackedInt32Array()
	for slot in range(1, 256):
		if seen[slot] == 1:
			out.append(slot)
	return out

func get_voxel_count() -> int:
	return voxels.size() / 4

func get_voxel_position(i: int) -> Vector3i:
	var b := i * 4
	return Vector3i(voxels[b], voxels[b + 1], voxels[b + 2])

func get_palette_index(i: int) -> int:
	return voxels[i * 4 + 3]
