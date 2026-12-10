class_name GrabTool
extends Node3D
## Picks up loose VoxelBodies light enough to carry and holds them at hold_point.
## Press "grab" to pick up, press again to drop.

@export var reach := 3.0
@export var max_carry_mass := 40.0
@export var hold_point: Node3D
## How hard the held body is pulled towards the hold point (1/s).
@export var pull_strength := 12.0
@export var max_pull_speed := 8.0
@export_flags_3d_physics var collision_mask := 1
@export var ignore: CollisionObject3D

var held: VoxelBody
var hint := ""


func is_holding() -> bool:
	return is_instance_valid(held)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("grab"):
		return
	if is_holding():
		_release()
		return
	var hit := _cast()
	var body := hit.get("collider") as VoxelBody
	if body == null:
		hint = ""
		return
	if body.freeze:
		hint = "%s is fixed in place - cut a piece off" % body.name
	elif body.mass > max_carry_mass:
		hint = "Too heavy: %.0f kg (max %.0f kg)" % [body.mass, max_carry_mass]
	else:
		held = body
		held.gravity_scale = 0.0
		held.sleeping = false
		hint = ""


func _physics_process(_delta: float) -> void:
	if not is_holding():
		held = null
		return
	var target := hold_point.global_position if hold_point != null else global_position - global_basis.z * 1.5
	var com := held.global_transform * held.center_of_mass
	var offset := target - com
	if offset.length() > reach * 1.5:
		_release()
		return
	held.linear_velocity = (offset * pull_strength).limit_length(max_pull_speed)
	held.angular_velocity *= 0.85
	hint = "Holding %s (%.1f kg)" % [held.name, held.mass]


func _release() -> void:
	if is_instance_valid(held):
		held.gravity_scale = 1.0
	held = null
	hint = ""


func _cast() -> Dictionary:
	var from := global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - global_basis.z * reach, collision_mask)
	if ignore != null:
		query.exclude = [ignore.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)
