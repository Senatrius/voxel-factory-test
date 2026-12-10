class_name TorchTool
extends Node3D
## Cutting torch. While "torch" is held, heats the VoxelBody in front of the nozzle; voxels melt
## away once they reach melting point. Attach under the camera; it aims along -Z.
##
## Power depends on distance: full up close, dropping off quickly (power_falloff), nothing past
## max_range. Heat goes into a soft spot, so neighbours warm up too and cut faster afterwards.

## Nothing is heated beyond this distance (meters).
@export var max_range := 2.0
## Power (y, 0..1) against distance as a fraction of max_range (x, 0..1).
@export var power_falloff: Curve
## Heat per second given to a cold voxel at the center at full power (1 = melting point).
## A body's heat_resistance divides this.
@export var heat_rate := 3.0
## Radius of the heated region around the flame axis, and how quickly heat fades away from the
## axis, in voxels.
@export var heat_radius_voxels := 2.0
@export var heat_spread_voxels := 1.0
## How far past the surface the flame keeps heating (meters). Lets it cut through thick plate
## and thin fins that run along the flame instead of across it.
@export var flame_depth := 0.1
## Thickness of the flame for hit detection, so it keeps catching the edges of a hole it made.
@export var flame_radius := 0.03
@export_flags_3d_physics var collision_mask := 1
## Body ignored by the flame, usually the player.
@export var ignore: CollisionObject3D

## Current power, 0..1 (0 when not firing or nothing in range).
var power := 0.0
var hint := ""

var _light: OmniLight3D
var _sparks: CPUParticles3D
var _shape := SphereShape3D.new()


func _ready() -> void:
	if power_falloff == null:
		power_falloff = _default_falloff()
	_shape.radius = flame_radius
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.55, 0.2)
	_light.omni_range = 1.5
	_light.light_energy = 0.0
	_light.top_level = true
	add_child(_light)

	_sparks = CPUParticles3D.new()
	_sparks.top_level = true
	_sparks.emitting = false
	_sparks.amount = 64
	_sparks.lifetime = 0.5
	_sparks.direction = Vector3.UP
	_sparks.spread = 60.0
	_sparks.initial_velocity_min = 0.8
	_sparks.initial_velocity_max = 3.0
	_sparks.gravity = Vector3(0.0, -9.8, 0.0)
	var spark_mesh := SphereMesh.new()
	spark_mesh.radius = 0.005
	spark_mesh.height = 0.01
	var spark_material := StandardMaterial3D.new()
	spark_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_material.albedo_color = Color(1.0, 0.75, 0.35)
	spark_mesh.material = spark_material
	_sparks.mesh = spark_mesh
	add_child(_sparks)


## Full power to 25% of range, about a third at half range, zero at max_range.
static func _default_falloff() -> Curve:
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 1.0))
	curve.add_point(Vector2(0.25, 1.0), 0.0, -2.2)
	curve.add_point(Vector2(0.5, 0.35), -1.6, -1.0)
	curve.add_point(Vector2(1.0, 0.0), 0.0, 0.0)
	return curve


func _physics_process(delta: float) -> void:
	power = 0.0
	var hit := {}
	if Input.is_action_pressed("torch"):
		hit = _cast()
		if hit.is_empty():
			hint = "Torch: nothing in range"
		else:
			power = power_falloff.sample_baked(clampf(hit.distance / max_range, 0.0, 1.0))
	else:
		hint = ""
	_update_effects(hit)
	if hit.is_empty():
		return

	var body := hit.collider as VoxelBody
	if body == null:
		hint = "Torch: not cuttable"
		return
	hint = "Torch %d%%" % roundi(power * 100.0)
	if power <= 0.0:
		return
	var normal: Vector3 = hit.normal
	# Start the flame half a voxel inside the surface and follow the aim from there.
	var entry: Vector3 = hit.position - normal * body.voxel_size * 0.5
	body.apply_heat(entry, -global_basis.z, flame_depth, heat_rate * power, delta, heat_radius_voxels, heat_spread_voxels)


## Sweeps a thin sphere along the aim. Returns {collider, position, normal, distance} or {}.
## The sweep finds how far the flame reaches; a ray gives the exact contact. When the sphere
## only grazed an edge the ray misses, so fall back to a contact query slightly further in.
func _cast() -> Dictionary:
	var space := get_world_3d().direct_space_state
	var from := global_position
	var direction := -global_basis.z
	var motion := direction * max_range
	var exclude: Array[RID] = []
	if ignore != null:
		exclude.append(ignore.get_rid())

	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _shape
	params.transform = Transform3D(Basis.IDENTITY, from)
	params.motion = motion
	params.collision_mask = collision_mask
	params.exclude = exclude
	var fractions := space.cast_motion(params)
	if fractions.is_empty() or fractions[1] >= 1.0:
		return {}
	var contact_center := from + motion * fractions[1]

	var ray := PhysicsRayQueryParameters3D.create(from, contact_center + direction * flame_radius * 2.0, collision_mask, exclude)
	var hit := space.intersect_ray(ray)
	if not hit.is_empty():
		return {
			"collider": hit.collider,
			"position": hit.position,
			"normal": hit.normal,
			"distance": from.distance_to(hit.position),
		}

	params.transform.origin = contact_center + direction * flame_radius * 0.5
	params.motion = Vector3.ZERO
	var info := space.get_rest_info(params)
	if info.is_empty():
		return {}
	var position: Vector3 = info.point
	return {
		"collider": instance_from_id(info.collider_id),
		"position": position,
		"normal": info.normal,
		"distance": from.distance_to(position),
	}


func _update_effects(hit: Dictionary) -> void:
	var active := power > 0.0 and not hit.is_empty() and hit.collider is VoxelBody
	_sparks.emitting = active
	if not active:
		_light.light_energy = 0.0
		return
	var normal: Vector3 = hit.normal
	_sparks.global_position = hit.position + normal * 0.01
	_sparks.direction = normal
	_sparks.initial_velocity_max = lerpf(1.0, 3.0, power)
	_light.global_position = hit.position + normal * 0.08
	_light.light_energy = randf_range(1.2, 2.2) * power
