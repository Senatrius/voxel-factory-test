@tool
class_name VoxelLootTable
extends Resource
## What can be found inside a container. One roll per container.

@export var items: Array[VoxelBodyPreset] = []
## Relative chance per item, same order as items. Missing weights count as 1.
@export var weights: PackedFloat32Array = PackedFloat32Array()
## Chance the container is empty.
@export_range(0.0, 1.0) var empty_chance := 0.3


## Rolls an item and places it in the middle of the container. Returns it, or null.
func spawn_inside(container: VoxelBody) -> VoxelBody:
	if items.is_empty() or randf() < empty_chance:
		return null
	var total := 0.0
	for i in items.size():
		total += weights[i] if i < weights.size() else 1.0
	var roll := randf() * total
	var preset: VoxelBodyPreset = items.back()
	for i in items.size():
		roll -= weights[i] if i < weights.size() else 1.0
		if roll <= 0.0:
			preset = items[i]
			break
	var item := preset.create_body()
	container.get_parent().add_child(item, true)
	var half := Vector3(item.grid.size) * item.voxel_size * 0.5
	var basis := container.global_basis
	var inside := Vector3(container.grid.size) * container.voxel_size * 0.5
	# Sit it on the inside floor: the first empty cell above the bottom in the centre column.
	inside.y = (_floor_height(container.grid) + 0.5) * container.voxel_size + half.y
	item.global_transform = Transform3D(basis, container.global_transform * inside - basis * half)
	item.linear_velocity = container.linear_velocity
	return item


static func _floor_height(grid: VoxelGrid) -> int:
	var column := Vector3i(grid.size.x / 2, 0, grid.size.z / 2)
	while column.y < grid.size.y and grid.get_cell(column) != 0:
		column.y += 1
	return column.y
