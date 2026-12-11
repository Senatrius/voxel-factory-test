@tool
class_name ScrapPreset
extends VoxelBodyPreset
## A piece of junk the player can cut up and sell: a voxel preset plus its scrap price and
## anything found inside it.

## Melt price per kilogram of the default material (ScrapMaterial multiplies it per voxel).
@export var value_per_kg := 1.0
## What may be found inside (lockers, safes). Rolled once per spawned object.
@export var contents: SpawnTable


func _on_placed(body: VoxelBody) -> void:
	if contents == null:
		return
	var item := contents.pick()
	if item == null:
		return
	# Sit it on the inside floor: the first empty cell above the bottom in the centre column.
	var center := Vector3(body.grid.size) * body.voxel_size * 0.5
	center.y = (_floor_height(body.grid) + 0.5) * body.voxel_size
	var spawned := item.spawn(body.get_parent(), body.global_transform.translated_local(center))
	spawned.linear_velocity = body.linear_velocity


static func _floor_height(grid: VoxelGrid) -> int:
	@warning_ignore("integer_division")
	var column := Vector3i(grid.size.x / 2, 0, grid.size.z / 2)
	while column.y < grid.size.y and grid.get_cell(column) != VoxelGrid.EMPTY:
		column.y += 1
	return column.y
