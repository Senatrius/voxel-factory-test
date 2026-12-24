class_name ScreenDevice
extends PowerDevice
## Powers a WorldScreen: the screen is on while the device is fed and its own mains switch is
## on. The switch is an Interactable child (inside a terminal's cabinet, say) with a lever that
## tilts; it belongs to the terminal itself, unlike a PowerSwitch out on the network. An optional
## indicator glows green when on, red when switched off with power available, and stays dark
## without power; an OmniLight3D child of the indicator glows with it (lights up the cabinet).

@export var screen: WorldScreen
## The device's own switch. Off: the screen stays dark even with power.
@export var mains_on := true:
	set(value):
		mains_on = value
		_update()
@export var lever: Node3D
## Lever tilt around its X axis when on and off (degrees).
@export var lever_on_degrees := -35.0
@export var lever_off_degrees := 35.0
@export var indicator: MeshInstance3D
@export var on_color := Color(0.35, 1.0, 0.4)
@export var standby_color := Color(1.0, 0.28, 0.15)

var _switch: Interactable
var _indicator_material := StandardMaterial3D.new()
var _indicator_light: OmniLight3D


func _ready() -> void:
	super()
	var found := find_children("*", "Interactable", true, false)
	_switch = found.front() if not found.is_empty() else null
	if _switch != null:
		_switch.interacted.connect(func(_by: Node) -> void: mains_on = not mains_on)
	if indicator != null:
		_indicator_material.albedo_color = Color(0.08, 0.08, 0.08)
		_indicator_material.emission_enabled = true
		indicator.material_override = _indicator_material
		var lights := indicator.find_children("*", "OmniLight3D", false, false)
		_indicator_light = lights.front() if not lights.is_empty() else null
	if screen != null:
		# Dark until the network has been worked out, then it powers up like it was switched on.
		screen.set_powered(false, false)
	_update()


## True while the screen has power and is switched on.
func is_on() -> bool:
	return powered and mains_on


func is_lit() -> bool:
	return is_on() and is_working()


func _on_powered_changed(_value: bool) -> void:
	_update()


func _update() -> void:
	if not is_node_ready():
		return
	update_body_lights()
	if screen != null:
		screen.powered = is_on()
	if lever != null:
		lever.rotation.x = deg_to_rad(lever_on_degrees if mains_on else lever_off_degrees)
	if _switch != null:
		_switch.prompt = "Switch terminal off" if mains_on else "Switch terminal on"
	if indicator != null:
		var lit := is_on() or powered
		_indicator_material.emission = on_color if is_on() else standby_color
		_indicator_material.emission_energy_multiplier = 3.0 if lit else 0.0
		if _indicator_light != null:
			_indicator_light.light_color = _indicator_material.emission
			_indicator_light.light_energy = 0.35 if lit else 0.0


func save_state(_context: SaveContext) -> Dictionary:
	return {"mains_on": mains_on}


func load_state(state: Dictionary, _context: SaveContext) -> void:
	mains_on = state.get("mains_on", mains_on)
