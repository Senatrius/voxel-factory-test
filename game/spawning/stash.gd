class_name Stash
extends Marker3D
## Hides one thing in a container the level places: a ticket in a certain locker. Once per game:
## a save remembers it was done. If the container is gone, the thing lies where this node is, so
## put the node somewhere sensible on the ground.

## Frames to wait for the spawners and their contents.
const SETTLE_FRAMES := 3

@export var item: VoxelBodyPreset
## The container's VoxelSpawner.
@export var container: VoxelSpawner

var _done := false
var _container_path := NodePath()


func _ready() -> void:
	add_to_group(SaveContext.GROUP)
	if container != null:
		# The spawner is gone by the time its body is there; the body remembers this path.
		_container_path = container.get_level_path()


func _physics_process(_delta: float) -> void:
	if Engine.get_physics_frames() % SETTLE_FRAMES != 0 or not _spawners_done():
		return
	set_physics_process(false)
	if _done:
		return
	_done = true
	if item != null and not _hide():
		item.spawn(get_parent(), global_transform)


func save_state(_context: SaveContext) -> Dictionary:
	return {"done": _done}


func load_state(state: Dictionary, _context: SaveContext) -> void:
	_done = state.get("done", false)


func _spawners_done() -> bool:
	return container == null or not is_instance_valid(container) or not container.is_inside_tree()


func _hide() -> bool:
	for node in get_tree().get_nodes_in_group(ContainerContents.GROUP):
		var holder := node as ContainerContents
		if holder.body == null or holder.body.spawner_path != _container_path or not owner.is_ancestor_of(holder):
			continue
		return holder.spawn_item_for_sure(item)
	return false
