class_name TorchTool
extends Node3D
## Cutting torch. While the "torch" action is held, burns a small sphere out of the VoxelBody
## under the crosshair at a fixed rate. Attach under the camera; it casts along -Z.

@export var reach := 2.5
## Radius of the burned sphere in meters. Roughly half the kerf width.
@export var radius := 0.035
## Burns per second while held. Together with radius this sets cutting speed.
@export var burn_rate := 30.0
@export_flags_3d_physics var collision_mask := 1
## Body ignored by the ray, usually the player.
@export var ignore: CollisionObject3D

var hint := ""

var _cooldown := 0.0
var _light: OmniLight3D
var _sparks: CPUParticles3D


func _ready() -> void:
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.55, 0.2)
	_light.omni_range = 1.5
	_light.light_energy = 0.0
	_light.top_level = true
	add_child(_light)

	_sparks = CPUParticles3D.new()
	_sparks.top_level = true
	_sparks.emitting = false
	_sparks.amount = 48
	_sparks.lifetime = 0.45
	_sparks.direction = Vector3.UP
	_sparks.spread = 70.0
	_sparks.initial_velocity_min = 1.0
	_sparks.initial_velocity_max = 3.0
	_sparks.gravity = Vector3(0.0, -9.8, 0.0)
	_sparks.scale_amount_min = 0.5
	_sparks.scale_amount_max = 1.0
	var spark_mesh := SphereMesh.new()
	spark_mesh.radius = 0.006
	spark_mesh.height = 0.012
	var spark_material := StandardMaterial3D.new()
	spark_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_material.albedo_color = Color(1.0, 0.7, 0.3)
	spark_mesh.material = spark_material
	_sparks.mesh = spark_mesh
	add_child(_sparks)


func _physics_process(delta: float) -> void:
	_cooldown -= delta
	var hit := {}
	if Input.is_action_pressed("torch"):
		hit = _cast()
	_update_effects(hit)

	if hit.is_empty():
		hint = ""
		return
	var body := hit.collider as VoxelBody
	if body == null:
		hint = "Torch: not cuttable"
		return
	hint = "Torch: cutting %s" % body.name
	if _cooldown > 0.0:
		return
	_cooldown = 1.0 / burn_rate
	var normal: Vector3 = hit.normal
	body.carve_sphere(hit.position - normal * radius * 0.5, radius)


func _cast() -> Dictionary:
	var from := global_position
	var to := from - global_basis.z * reach
	var query := PhysicsRayQueryParameters3D.create(from, to, collision_mask)
	if ignore != null:
		query.exclude = [ignore.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)


func _update_effects(hit: Dictionary) -> void:
	var active := not hit.is_empty() and hit.collider is VoxelBody
	_sparks.emitting = active
	if active:
		var normal: Vector3 = hit.normal
		_sparks.global_position = hit.position + normal * 0.01
		_sparks.direction = normal
		_light.global_position = hit.position + normal * 0.08
		_light.light_energy = randf_range(1.5, 2.5)
	else:
		_light.light_energy = 0.0
