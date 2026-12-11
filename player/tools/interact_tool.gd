class_name InteractTool
extends Node3D
## Uses the Interactable under the crosshair with the interact action (E). Sits under the camera
## and looks along -Z. `focus` is what would be used, for the HUD.

@export var reach := 2.2
@export_flags_3d_physics var collision_mask := 1
## Body ignored by the ray, usually the player.
@export var ignore: CollisionObject3D

## The Interactable under the crosshair, or null.
var focus: Interactable


## "[E] Turn on", or "" when there is nothing to use.
func get_prompt() -> String:
	if focus == null:
		return ""
	return "[E] %s" % focus.get_prompt()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(InputActions.INTERACT) and focus != null:
		focus.interact(owner if owner != null else self)
		get_viewport().set_input_as_handled()


func _physics_process(_delta: float) -> void:
	var from := global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - global_basis.z * reach, collision_mask)
	if ignore != null:
		query.exclude = [ignore.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	focus = Interactable.find(hit.get("collider"), hit.get("position", Vector3.ZERO)) if not hit.is_empty() else null
