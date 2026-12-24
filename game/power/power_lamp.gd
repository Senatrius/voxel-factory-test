class_name PowerLamp
extends PowerDevice
## Lights up while powered and working. `light` and `glow` (an emissive mesh, for a bulb that
## isn't painted in the palette's light slots) are shown only while lit. A dusk-to-dawn lamp also needs it to be dark (DayNightCycle.is_dark; always, where
## there is no day-night cycle).

@export var light: Light3D
@export var glow: Node3D
@export var dusk_to_dawn := false

var _cycle: DayNightCycle


func _ready() -> void:
	super()
	if dusk_to_dawn:
		# The cycle may be later in the tree: look once everything is in.
		_find_cycle.call_deferred()
	_update()


func is_lit() -> bool:
	return powered and is_working() and (not dusk_to_dawn or _cycle == null or _cycle.is_dark())


func _find_cycle() -> void:
	_cycle = DayNightCycle.find(get_tree())
	if _cycle != null:
		_cycle.dark_changed.connect(func(_dark: bool) -> void: _update())
	_update()


func _on_powered_changed(_value: bool) -> void:
	_update()


func _update() -> void:
	var lit := is_lit()
	if light != null:
		light.visible = lit
	if glow != null:
		glow.visible = lit
	update_body_lights()
