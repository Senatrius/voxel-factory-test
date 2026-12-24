class_name ScrapHeap
extends Node3D
## A heap of real junk: every piece can be pulled out, cut and melted, and what lay on it comes
## down. The pieces start where they once settled (a ScrapHeapLayout) and asleep, so a full heap
## costs next to nothing until someone touches it. New junk drops on top now and then, while the
## player is elsewhere.
##
## The node is on the ground, at the middle of a heap in the open or of the back of one against a
## wall (which runs out along +X); drop_from and drop_to say where its pieces fell. A wide, flat
## box makes a field of litter instead of a heap.
## After changing the table, the mound or the walls, settle it again:
##   godot --headless --path . res://world/scrap_heap/settle_heaps.tscn

const GROUP := &"scrap_heaps"
## Time all heaps together spend per physics step making their pieces while the level starts (ms).
const START_BUDGET := 5.0

@export var layout: ScrapHeapLayout
## What drops on it later (and what settle_heaps.tscn builds it from).
@export var table: SpawnTable
@export var target_count := 50
## Seconds between new pieces while there are fewer than target_count; 0: none ever come.
@export var restock_interval := 25.0
## Nothing drops while the player is nearer than this (m).
@export var restock_distance := 9.0
## New pieces drop within this box: x and z from the node, y is the height (m).
@export var drop_from := Vector3(0.6, 3.0, -2.3)
@export var drop_to := Vector3(3.0, 3.4, 2.3)
## Whether pieces fall any way up. Off: upright, turned any way (cars, tanks, barriers).
@export var tumble := true
## Pieces further out than this no longer belong to the heap (m).
@export var reach := 7.5

## The physics step the budget below belongs to, and what is spent of it (us).
static var _budget_step := -1
static var _budget_spent := 0

var _items: Array[VoxelBody] = []
## Made this start, not yet let go.
var _held: Array[VoxelBody] = []
var _next := 0
var _timer := 0.0


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group(SaveContext.GROUP)
	_timer = restock_interval
	if table != null:
		table.prewarm()


func _physics_process(delta: float) -> void:
	if layout != null and _next < layout.presets.size():
		_stock()
		return
	if not _held.is_empty():
		_let_go()
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = restock_interval
	if restock_interval > 0.0 and table != null and get_items().size() < target_count and _player_is_away():
		_items.append(drop(table.pick()))


## The pieces still lying in the heap.
func get_items() -> Array[VoxelBody]:
	var here: Array[VoxelBody] = []
	for i in _items.size():
		var item: Variant = _items[i]
		if is_instance_valid(item) and (item as VoxelBody).global_position.distance_to(global_position) < reach:
			here.append(item as VoxelBody)
	_items = here
	return here.duplicate()


## Whether everything it starts with is there.
func is_stocked() -> bool:
	return layout == null or (_next >= layout.presets.size() and _held.is_empty())


## Lets a new piece fall on the heap, any way up.
func drop(preset: VoxelBodyPreset) -> VoxelBody:
	var spot := Vector3(randf_range(drop_from.x, drop_to.x), randf_range(drop_from.y, drop_to.y), randf_range(drop_from.z, drop_to.z))
	var body := preset.create_body()
	var turned := Basis.from_euler(Vector3(randf(), randf(), randf()) * TAU) if tumble else Basis(Vector3.UP, randf() * TAU)
	return preset.place(body, get_parent(), global_transform * Transform3D(turned, spot - turned * (body.get_extent() * 0.5)),
			VoxelBodyPreset.Pivot.ORIGIN)


func save_state(context: SaveContext) -> Dictionary:
	var ids := PackedInt32Array()
	for item in get_items():
		if not item.is_queued_for_deletion():
			ids.append(context.id_of(item))
	return {"items": ids, "next": _next}


func load_state(state: Dictionary, context: SaveContext) -> void:
	_next = state.get("next", 0)
	_items.clear()
	for id: int in state.get("items", PackedInt32Array()):
		var item := context.body_of(id)
		if item != null:
			_items.append(item)


## Makes pieces while there is time left in this step.
func _stock() -> void:
	if Engine.get_physics_frames() != _budget_step:
		_budget_step = Engine.get_physics_frames()
		_budget_spent = 0
	while _next < layout.presets.size() and _budget_spent < START_BUDGET * 1000.0:
		var start := Time.get_ticks_usec()
		_items.append(_put(layout.presets[_next], layout.places[_next]))
		_next += 1
		_budget_spent += Time.get_ticks_usec() - start


func _put(preset: VoxelBodyPreset, at: Transform3D) -> VoxelBody:
	var body := preset.place(preset.create_body(), get_parent(), global_transform * at, VoxelBodyPreset.Pivot.ORIGIN)
	# A body can't be put to sleep before the physics engine has taken it in, and what it rests
	# on may not be there yet: held still until the heap is complete.
	body.freeze = true
	_held.append(body)
	return body


func _let_go() -> void:
	for body in _held:
		if is_instance_valid(body):
			body.freeze = false
			body.sleeping = true
	_held.clear()


func _player_is_away() -> bool:
	var player := get_tree().get_first_node_in_group(Player.GROUP) as Player
	return player == null or player.global_position.distance_to(global_position) > restock_distance
