class_name Flashlight
extends SpotLight3D
## A head torch on the player's camera: the flashlight action (F) turns it on and off. Sits a
## little right of and below the eyes, so what it lights casts shadows the player can see.

signal toggled(on: bool)


func _ready() -> void:
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(InputActions.FLASHLIGHT):
		toggle()


func is_on() -> bool:
	return visible


func toggle() -> void:
	visible = not visible
	toggled.emit(visible)
