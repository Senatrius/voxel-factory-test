class_name Gameplay
extends Node
## The gameplay layer of a level: HUD, pause menu, debug overlay, slag beads and floating
## feedback. Instance game/gameplay.tscn once in every playable level next to a Player; its
## parts find the player through Player.GROUP.
##
## When the level is the running scene, it is also what the game saves and loads (SaveGame). A
## level a test loads under itself is not.


func _enter_tree() -> void:
	if owner != null and get_tree().current_scene == owner:
		SaveGame.open(owner)
