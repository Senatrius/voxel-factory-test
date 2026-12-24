@tool
class_name Blueprint
extends Resource
## Something the fabricator can make: a voxel model built one voxel at a time for one slag each,
## and what the player gets when they take the finished thing: an unlock (a torch tip), or a
## scene that takes over from the item on the plate (`deploys`: a drone that flies off).

## Names it in saves: don't change it once released.
@export var id: StringName
@export var display_name := ""
@export_multiline var description := ""
## The model (any VoxelSource; usually a VoxelModelSource with a .vox).
@export var source: VoxelSource
## Size of one built voxel (meters).
@export var voxel_size := 0.01
## Known from the start. Else the player has to find its ticket (Tickets, TicketFeature).
@export var starts_known := false
## What taking the finished item gives (UnlockId).
@export var grants: StringName
## What the player must have first (UnlockId): a cartridge needs its scanner.
@export var requires: StringName
## Only one ever: once the player has `grants`, it can't be built again.
@export var once := true
## Scene that replaces the finished item when it is taken (placed where the item stood, then
## `activate(blueprint)` is called on it if it has that method). Null: the item just goes.
@export var deploys: PackedScene
## Group the deployed things join, and how many may be active at once (0 = no limit): the
## fabricator won't start another while that many exist. Raise it with an upgrade later.
@export var active_group: StringName
@export_range(0, 64) var max_active := 0
## Verb of the E prompt on the finished item: "Take Wide nozzle", "Activate Hauler drone".
@export var take_verb := "Take"

var _grid: VoxelGrid
var _order := PackedInt32Array()


## The model's voxels (built once, cached).
func get_grid() -> VoxelGrid:
	if _grid == null and source != null:
		_grid = source.build_grid()
	return _grid


## Model palette (index -> colour), as in the .vox.
func get_palette() -> PackedColorArray:
	return source.get_palette() if source != null else PackedColorArray()


## Slag it takes: one per voxel.
func get_slag_cost() -> int:
	return get_build_order().size()


## Grid indices of the solid voxels in the order they are built: bottom layer first, each layer
## row by row, every other row backwards (like a printer head going back and forth).
func get_build_order() -> PackedInt32Array:
	if not _order.is_empty() or get_grid() == null:
		return _order
	var grid := get_grid()
	var size := grid.size
	for y in size.y:
		for z in size.z:
			var backwards := (y * size.z + z) % 2 == 1
			for i in size.x:
				var x := size.x - 1 - i if backwards else i
				var idx := grid.index_of(Vector3i(x, y, z))
				if grid.cells[idx] != VoxelGrid.EMPTY:
					_order.append(idx)
	return _order


## Size of the model in meters.
func get_extent() -> Vector3:
	return Vector3(get_grid().size) * voxel_size if get_grid() != null else Vector3.ZERO


## Seconds to build at the given rate.
func get_build_seconds(seconds_per_voxel: float) -> float:
	return get_slag_cost() * seconds_per_voxel


## Whether it can be built now: not a one-off the player already has, and under its limit.
func is_available() -> bool:
	return get_unavailable_reason() == ""


## Why it can't be built now ("" if it can): "owned", "1 / 1 active".
func get_unavailable_reason() -> String:
	if once and grants != &"" and Unlocks.has(grants):
		return "owned"
	if not Unlocks.has(requires):
		return "needs %s" % String(requires).replace("_", " ")
	if max_active > 0 and get_active_count() >= max_active:
		return "%d / %d active" % [get_active_count(), max_active]
	return ""


## How many of the deployed things exist right now (members of active_group).
func get_active_count() -> int:
	if active_group == &"":
		return 0
	var tree := Engine.get_main_loop() as SceneTree
	return tree.get_node_count_in_group(active_group) if tree != null else 0
