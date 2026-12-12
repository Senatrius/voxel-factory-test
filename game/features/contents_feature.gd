@tool
class_name ContentsFeature
extends PropFeature
## Things to find inside or on top of a prop: rolls the table and sets each item down loose, as
## its own body, where it fits. Items go on the inside floor (found from the centre column) or
## on the given levels (shelves), at random spots whose space is empty in the prop's voxels and
## mostly supported from below, never overlapping each other. The prop becomes a container
## (ContainerContents): items start attached to it and ride along until something frees them.

## How many items to try per level. Each roll can come up empty (the table's empty_chance).
const ATTEMPTS_PER_ITEM := 40
## Share of an item's footprint that must rest on voxels (shelves with holes, uneven floors).
const MIN_SUPPORT := 0.4

@export var table: SpawnTable
@export_range(1, 16) var rolls := 1
## Heights (in voxels of the model) of the surfaces to put things on, e.g. the top of each shelf.
## Empty: the inside floor, found from the centre column.
@export var levels: PackedInt32Array = PackedInt32Array()
## Whether the prop closes around its contents when its doors are shut (a locker, a safe), so
## they stay attached however it moves. Off for open shelves (see ContainerContents).
@export var enclosed := true


func apply(body: VoxelBody) -> void:
	var holder := ContainerContents.new()
	holder.name = "Contents"
	holder.enclosed = enclosed
	body.add_child(holder)
	if table == null:
		return
	var surfaces := levels if not levels.is_empty() else PackedInt32Array([_floor_height(body.grid)])
	for level in surfaces:
		var taken: Array[AABB] = []
		for i in rolls:
			var preset := table.pick()
			if preset != null:
				_place(body, holder, preset, level, taken)


func prewarm() -> void:
	if table != null:
		table.prewarm()


## Puts one item on the surface at `level`, attached, or drops the roll if there is no room.
func _place(body: VoxelBody, holder: ContainerContents, preset: VoxelBodyPreset, level: int, taken: Array[AABB]) -> void:
	var item := preset.create_body()
	var footprint := Vector3i((item.get_extent() / body.voxel_size).ceil())
	var grid := body.grid
	if footprint.x > grid.size.x or footprint.z > grid.size.z or level + footprint.y > grid.size.y:
		item.free()
		return
	for attempt in ATTEMPTS_PER_ITEM:
		var corner := Vector3i(randi_range(0, grid.size.x - footprint.x), level,
				randi_range(0, grid.size.z - footprint.z))
		# One voxel of air around each item, so neighbours don't start touching.
		var space := AABB(Vector3(corner) - Vector3(1, 0, 1), Vector3(footprint) + Vector3(2, 0, 2))
		if taken.any(func(other: AABB) -> bool: return other.intersects(space)):
			continue
		if not _is_free(grid, corner, footprint) or _support(grid, corner, footprint) < MIN_SUPPORT:
			continue
		taken.append(space)
		var bottom_center := (Vector3(corner) + Vector3(footprint.x, 0.0, footprint.z) * 0.5) * body.voxel_size
		# Face either way; the footprint stays the same.
		var turn := Basis(Vector3.UP, PI) if randf() < 0.5 else Basis.IDENTITY
		preset.place(item, body.get_parent(), body.global_transform * Transform3D(turn, bottom_center))
		item.linear_velocity = body.linear_velocity
		holder.attach(item)
		return
	item.free()


static func _is_free(grid: VoxelGrid, corner: Vector3i, size: Vector3i) -> bool:
	for y in range(corner.y, corner.y + size.y):
		for z in range(corner.z, corner.z + size.z):
			for x in range(corner.x, corner.x + size.x):
				if grid.get_cell(Vector3i(x, y, z)) != VoxelGrid.EMPTY:
					return false
	return true


## Share of the footprint with a solid voxel right below it.
static func _support(grid: VoxelGrid, corner: Vector3i, size: Vector3i) -> float:
	if corner.y == 0:
		return 1.0
	var solid := 0
	for z in range(corner.z, corner.z + size.z):
		for x in range(corner.x, corner.x + size.x):
			if grid.get_cell(Vector3i(x, corner.y - 1, z)) != VoxelGrid.EMPTY:
				solid += 1
	return float(solid) / float(size.x * size.z)


## The first empty cell above the bottom in the centre column, skipping any gap under the
## bottom (a locker on feet).
static func _floor_height(grid: VoxelGrid) -> int:
	@warning_ignore("integer_division")
	var column := Vector3i(grid.size.x / 2, 0, grid.size.z / 2)
	while column.y < grid.size.y and grid.get_cell(column) == VoxelGrid.EMPTY:
		column.y += 1
	while column.y < grid.size.y and grid.get_cell(column) != VoxelGrid.EMPTY:
		column.y += 1
	return column.y
