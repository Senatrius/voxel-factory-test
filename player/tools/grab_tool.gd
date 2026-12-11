class_name GrabTool
extends Node3D
## Picks up loose VoxelBodies light enough to carry and holds them at hold_point.
## The grab action picks up or drops; the torch action while holding throws. Also reports what
## the player is looking at, for the HUD.

## Base carrying limit; the Carry strength upgrade multiplies it.
@export var max_carry_mass := 40.0
@export var reach := 3.0
@export var hold_point: Node3D
## How hard the held body is pulled towards the hold point (1/s).
@export var pull_strength := 12.0
@export var max_pull_speed := 8.0
## Held pieces stay at most this far below eye level, so looking down at a crucible or a table
## doesn't drag them into its rim.
@export var max_hold_drop := 0.55
## Throw speed for light pieces; heavy pieces are thrown slower.
@export var throw_speed := 9.0
## Pieces up to this mass get the full throw speed.
@export var full_throw_mass := 8.0
@export_flags_3d_physics var collision_mask := 1
@export var ignore: CollisionObject3D

var held: VoxelBody
## Status line for the HUD.
var hint := ""
## The loose or fixed VoxelBody under the crosshair (not while holding).
var looked_at: VoxelBody
## Set when a trigger press was used to throw; the torch waits for release.
var trigger_consumed := false


func is_holding() -> bool:
	return is_instance_valid(held)


func get_carry_limit() -> float:
	return Upgrades.get_value(UpgradeId.CARRY_STRENGTH, max_carry_mass)


func can_carry(body: VoxelBody) -> bool:
	return body != null and not body.freeze and body.mass <= get_carry_limit()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(InputActions.TORCH) and is_holding():
		_throw()
		trigger_consumed = true
		get_viewport().set_input_as_handled()
		return
	if not event.is_action_pressed(InputActions.GRAB):
		return
	if is_holding():
		_release()
		return
	var body := _cast().get("collider") as VoxelBody
	if body == null:
		hint = ""
	elif body.freeze:
		hint = "%s is fixed in place - cut a piece off" % body.get_display_name()
	elif not can_carry(body):
		hint = "Too heavy: %.0f kg (you can lift %.0f kg) - cut it smaller" % [body.mass, get_carry_limit()]
	else:
		held = body
		held.gravity_scale = 0.0
		held.sleeping = false
		hint = ""


func _physics_process(_delta: float) -> void:
	if not is_holding():
		held = null
		looked_at = _cast().get("collider") as VoxelBody
		return
	looked_at = null
	if not can_carry(held):
		_release()
		return
	var target := hold_point.global_position if hold_point != null else global_position - global_basis.z * 1.5
	target.y = maxf(target.y, global_position.y - max_hold_drop)
	var com := held.global_transform * held.center_of_mass
	var offset := target - com
	if offset.length() > reach * 1.5:
		_release()
		return
	held.linear_velocity = (offset * pull_strength).limit_length(max_pull_speed)
	held.angular_velocity *= 0.85
	hint = ""


func _throw() -> void:
	var body := held
	_release()
	var speed := throw_speed * clampf(full_throw_mass / maxf(body.mass, 0.01), 0.3, 1.0)
	body.linear_velocity = -global_basis.z * speed + Vector3.UP * speed * 0.15
	body.angular_velocity = Vector3(randf_range(-2.0, 2.0), randf_range(-2.0, 2.0), randf_range(-2.0, 2.0))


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
