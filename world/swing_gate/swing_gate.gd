class_name SwingGate
extends Node3D
## A pair of heavy gate leaves that swing open for good when the player uses either of them.
## Each leaf is an AnimatableBody3D with its origin on its hinge and an Interactable on it; the
## leaves shove aside whatever lies in their way.

signal opened

## Swings by +open_degrees around its own Y axis; `right` by the same the other way.
@export var left: AnimatableBody3D
@export var right: AnimatableBody3D
@export_range(0.0, 180.0) var open_degrees := 88.0
@export var open_time := 3.2
@export var sound: SoundCue

var is_open := false

## How far along the swing it is (0 shut, 1 open).
var _swing := 0.0


func _ready() -> void:
	add_to_group(SaveContext.GROUP)
	for handle in _handles():
		handle.interacted.connect(func(_by: Node) -> void: open())
	set_physics_process(false)


func open() -> void:
	if is_open:
		return
	is_open = true
	for handle in _handles():
		handle.enabled = false
	Sounds.play_at(sound, global_position)
	set_physics_process(true)
	opened.emit()


func save_state(_context: SaveContext) -> Dictionary:
	return {"open": is_open}


func load_state(state: Dictionary, _context: SaveContext) -> void:
	is_open = state.get("open", false)
	_swing = float(is_open)
	for handle in _handles():
		handle.enabled = not is_open
	_place_leaves()


func _physics_process(delta: float) -> void:
	_swing = minf(_swing + delta / open_time, 1.0)
	_place_leaves()
	if _swing >= 1.0:
		set_physics_process(false)


func _place_leaves() -> void:
	# Heavy things start slowly and are braked by their hinges.
	var angle := deg_to_rad(open_degrees) * smoothstep(0.0, 1.0, _swing)
	left.rotation.y = angle
	right.rotation.y = -angle


func _handles() -> Array[Interactable]:
	var handles: Array[Interactable] = []
	handles.assign(find_children("*", "Interactable", true, false))
	return handles
