class_name InteractTool
extends Node3D
## Uses the Interactable under the crosshair with the interact action (E). Sits under the camera
## and looks along -Z. `focus` is what would be used, for the HUD.

@export var reach := 2.2
## When the exact ray misses, a sphere of this radius is swept along it instead. Forgives aiming
## a hair off an edge, and rays slipping through seams in merged voxel collision meshes.
@export var aim_radius := 0.03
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
	var hit := _aim()
	focus = Interactable.find(hit.get("collider"), hit.get("position", Vector3.ZERO)) if not hit.is_empty() else null
	var body := hit.get("collider") as VoxelBody
	if body != null:
		# What the player aims at collides exactly (see VoxelBody.collision_detail).
		body.request_detailed_collision()


## What is under the crosshair: {collider, position}, or empty.
func _aim() -> Dictionary:
	var space := get_world_3d().direct_space_state
	var from := global_position
	var motion := -global_basis.z * reach
	var exclude: Array[RID] = []
	if ignore != null:
		exclude.append(ignore.get_rid())
	var ray := PhysicsRayQueryParameters3D.create(from, from + motion, collision_mask, exclude)
	var hit := space.intersect_ray(ray)
	if not hit.is_empty() or aim_radius <= 0.0:
		return hit
	var sphere := SphereShape3D.new()
	sphere.radius = aim_radius
	var sweep := PhysicsShapeQueryParameters3D.new()
	sweep.shape = sphere
	sweep.transform = Transform3D(Basis.IDENTITY, from)
	sweep.motion = motion
	sweep.collision_mask = collision_mask
	sweep.exclude = exclude
	var fractions := space.cast_motion(sweep)
	if fractions.is_empty() or fractions[1] >= 1.0:
		return {}
	sweep.transform.origin = from + motion * fractions[1]
	sweep.motion = Vector3.ZERO
	var rest := space.get_rest_info(sweep)
	if rest.is_empty():
		return {}
	return {"collider": instance_from_id(rest.collider_id), "position": rest.point}
