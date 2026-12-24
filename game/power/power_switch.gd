class_name PowerSwitch
extends PowerDevice
## Joins its sockets while switched on. Flipped with an Interactable child; the lever (any child
## node) tilts to show the state.

@export var on := false:
	set(value):
		on = value
		PowerGrid.mark_dirty()
		_update()
@export var lever: Node3D
## Lever tilt around its X axis when off and on (degrees).
@export var lever_off_degrees := 35.0
@export var lever_on_degrees := -35.0

var _interactable: Interactable


func _ready() -> void:
	super()
	var found := find_children("*", "Interactable", true, false)
	_interactable = found.front() if not found.is_empty() else null
	if _interactable != null:
		_interactable.interacted.connect(func(_by: Node) -> void: on = not on)
	_update()


func conducts() -> bool:
	return on and is_working()


func _update() -> void:
	if not is_node_ready():
		return
	if lever != null:
		lever.rotation.x = deg_to_rad(lever_on_degrees if on else lever_off_degrees)
	if _interactable != null:
		_interactable.prompt = "Switch off" if on else "Switch on"


func save_state(_context: SaveContext) -> Dictionary:
	return {"on": on}


func load_state(state: Dictionary, _context: SaveContext) -> void:
	on = state.get("on", on)
