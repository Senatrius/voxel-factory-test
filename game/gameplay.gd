class_name Gameplay
extends Node
## The gameplay layer of a level: HUD, upgrade shop, debug overlay, slag beads and floating
## feedback. Instance game/gameplay.tscn once in every playable level next to a Player; its
## parts find the player through Player.GROUP.


# Unhandled, so an open menu gets Esc first and closes instead.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(InputActions.CANCEL):
		get_tree().quit()
