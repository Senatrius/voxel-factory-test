class_name PowerSource
extends PowerDevice
## Feeds power into everything wired to it while running and working: a generator. Can be
## started and stopped with an Interactable child.

@export var running := true:
	set(value):
		running = value
		PowerGrid.mark_dirty()
		_update()
## Shown while running (an indicator light, an exhaust flicker). Optional.
@export var running_indicator: Node3D

var _interactable: Interactable


func _ready() -> void:
	super()
	var found := find_children("*", "Interactable", true, false)
	_interactable = found.front() if not found.is_empty() else null
	if _interactable != null:
		_interactable.interacted.connect(func(_by: Node) -> void: running = not running)
	_update()


func is_source() -> bool:
	return running and is_working()


func _update() -> void:
	if not is_node_ready():
		return
	if running_indicator != null:
		running_indicator.visible = is_source()
	if _interactable != null:
		_interactable.prompt = "Stop generator" if running else "Start generator"


func save_state(_context: SaveContext) -> Dictionary:
	return {"running": running}


func load_state(state: Dictionary, _context: SaveContext) -> void:
	running = state.get("running", running)
