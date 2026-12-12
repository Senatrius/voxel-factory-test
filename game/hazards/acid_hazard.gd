class_name AcidHazard
extends Hazard
## Battery acid. Cutting into it (or overheating the battery until it vents) lets it leak: an
## AcidPuddle spreads on whatever is below the hole and eats into voxel bodies it touches for a
## while, the battery itself included. One leak per battery.

## The puddle that spreads where the acid lands.
@export var puddle_scene: PackedScene


func _on_breach(point: Vector3, _outward: Vector3) -> void:
	_leak(point)


func _go_off() -> void:
	_leak(get_part_center())


func _leak(point: Vector3) -> void:
	spent = true
	if puddle_scene == null:
		return
	var puddle := puddle_scene.instantiate() as AcidPuddle
	body.get_parent().add_child(puddle)
	puddle.place_below(point, body)
