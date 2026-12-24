class_name ScannerTool
extends Node3D
## The scanner: Tab takes it out or puts it away, R cycles its modes. Each mode is a ScannerMode
## child (wires, components, ...) that draws its overlay in the world while it is the current
## mode; add a mode by adding a child. While the scanner is out the torch is put away
## (`toggled`; the Player holsters it).

signal toggled(active: bool)
signal mode_changed(mode: ScannerMode)

## Whether the scanner is out.
var active := false
var _current: ScannerMode


func _ready() -> void:
	for child in get_children():
		if child is ScannerMode:
			child.scanner = self
			child.visible = false
	Unlocks.revoked.connect(_on_revoked)


## Whether the player has a scanner at all.
func is_owned() -> bool:
	return Unlocks.has(UnlockId.SCANNER)


## The modes the player has.
func get_modes() -> Array[ScannerMode]:
	var modes: Array[ScannerMode] = []
	for child in get_children():
		if child is ScannerMode and Unlocks.has(child.unlock):
			modes.append(child)
	return modes


## The current mode (whether or not the scanner is out), or null without modes.
func get_mode() -> ScannerMode:
	var modes := get_modes()
	if not modes.has(_current):
		_current = modes.front() if not modes.is_empty() else null
	return _current


## Out or away. Without a scanner it stays away.
func set_active(value: bool) -> void:
	if value == active or (value and not is_owned()):
		return
	active = value
	var mode := get_mode()
	if mode != null:
		if active:
			mode.enter()
		else:
			mode.exit()
	toggled.emit(active)


func next_mode() -> void:
	var modes := get_modes()
	if modes.is_empty():
		return
	var mode := get_mode()
	if active:
		mode.exit()
	_current = modes[(modes.find(mode) + 1) % modes.size()]
	if active:
		_current.enter()
	mode_changed.emit(_current)


## A new game: nothing stays out that is no longer there.
func _on_revoked(id: StringName) -> void:
	if id == UnlockId.SCANNER:
		set_active(false)
	elif active and _current != null and _current.unlock == id:
		_current.exit()
		get_mode().enter()


func _unhandled_input(event: InputEvent) -> void:
	if is_owned() and event.is_action_pressed(InputActions.SCANNER):
		set_active(not active)
		get_viewport().set_input_as_handled()
	elif active and event.is_action_pressed(InputActions.TOOL_MODE):
		next_mode()
		get_viewport().set_input_as_handled()
