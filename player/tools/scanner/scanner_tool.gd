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
var _index := 0


func _ready() -> void:
	for mode in get_modes():
		mode.scanner = self
		mode.visible = false


func get_modes() -> Array[ScannerMode]:
	var modes: Array[ScannerMode] = []
	for child in get_children():
		if child is ScannerMode:
			modes.append(child)
	return modes


## The current mode (whether or not the scanner is out), or null without modes.
func get_mode() -> ScannerMode:
	var modes := get_modes()
	return modes[_index % modes.size()] if not modes.is_empty() else null


func set_active(value: bool) -> void:
	if value == active:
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
	if active:
		get_mode().exit()
	_index = (_index + 1) % modes.size()
	if active:
		get_mode().enter()
	mode_changed.emit(get_mode())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(InputActions.SCANNER):
		set_active(not active)
		get_viewport().set_input_as_handled()
	elif active and event.is_action_pressed(InputActions.SCANNER_MODE):
		next_mode()
		get_viewport().set_input_as_handled()
