class_name PowerLamp
extends PowerDevice
## Lights up while powered and working. `light` and `glow` (an emissive bulb mesh) are shown only
## while lit.

@export var light: Light3D
@export var glow: Node3D


func _ready() -> void:
	super()
	_update()


func is_lit() -> bool:
	return powered and is_working()


func _on_powered_changed(_value: bool) -> void:
	_update()


func _update() -> void:
	var lit := is_lit()
	if light != null:
		light.visible = lit
	if glow != null:
		glow.visible = lit
