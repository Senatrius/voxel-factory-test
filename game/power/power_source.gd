class_name PowerSource
extends PowerDevice
## Feeds power into everything wired to it while running and working: a generator. Can be
## started and stopped with an Interactable child.

@export var running := true:
	set(value):
		running = value
		PowerGrid.mark_dirty()
		_update(true)
## Shown while running (an indicator light, an exhaust flicker). Optional.
@export var running_indicator: Node3D
## The engine: starts, runs and stops with it. Optional.
@export var sound: MachineSound

var _interactable: Interactable
var _loading := false


func _ready() -> void:
	super()
	var found := find_children("*", "Interactable", true, false)
	_interactable = found.front() if not found.is_empty() else null
	if _interactable != null:
		_interactable.interacted.connect(func(_by: Node) -> void: running = not running)
	_update(false)


func is_source() -> bool:
	return running and is_working()


## animate: it was started or stopped just now, so it is heard doing so.
func _update(animate: bool) -> void:
	if not is_node_ready():
		return
	if sound != null:
		sound.set_running(is_source(), animate and not _loading)
	if running_indicator != null:
		running_indicator.visible = is_source()
	if _interactable != null:
		_interactable.prompt = "Stop generator" if running else "Start generator"


func save_state(_context: SaveContext) -> Dictionary:
	return {"running": running}


func load_state(state: Dictionary, _context: SaveContext) -> void:
	_loading = true
	running = state.get("running", running)
	_loading = false
