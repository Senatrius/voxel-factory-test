class_name Blast
extends Node3D
## An explosion: blows a crater into voxel bodies, heats everything near it (things glow, thin
## parts melt, other hazards get closer to going off), pushes bodies away, shakes and pushes the
## player, and shows the fireball. Lives for a moment afterwards to push pieces that break off
## the bodies it hit a few frames later (fracture runs in the background).
##
##   Blast.detonate(level, point, blast_def)

const EFFECT_SCENE_PATH := "res://world/hazards/effects/explosion.tscn"
## Seconds the blast keeps pushing pieces that break off the bodies it hit.
const LINGER := 1.0
const MAX_RESULTS := 256

var def: BlastDef

static var _effect_scene: PackedScene

## Bodies already pushed, by instance id.
var _pushed: Dictionary[int, bool] = {}
var _age := 0.0


## Sets off a blast at a world point. parent: where the effect and blast node live (the level).
static func detonate(parent: Node, point: Vector3, blast_def: BlastDef) -> Blast:
	var blast := Blast.new()
	blast.name = "Blast"
	blast.def = blast_def
	parent.add_child(blast)
	blast.global_position = point
	blast._go()
	return blast


func _go() -> void:
	if _effect_scene == null:
		_effect_scene = load(EFFECT_SCENE_PATH)
	var effect: ExplosionEffect = _effect_scene.instantiate()
	effect.size = def.visual_scale
	effect.fire = def.fire
	effect.flash_color = def.flash_color
	get_parent().add_child(effect)
	effect.global_position = global_position
	Sounds.play_at(def.sound, global_position, clampf(linear_to_db(def.visual_scale) * 0.6, -9.0, 3.0),
			clampf(pow(def.visual_scale, -0.3), 0.7, 1.7))

	var bodies := _bodies_in(def.radius)
	for body in bodies:
		var voxels := body as VoxelBody
		if voxels != null:
			voxels.piece_detached.connect(_push, CONNECT_REFERENCE_COUNTED)
			_wreck(voxels)
	# Push after carving, so what is left moves; pieces that break off are pushed as they appear.
	for body in _bodies_in(def.radius):
		_push(body)
	for node in get_tree().get_nodes_in_group(Hazard.GROUP):
		var hazard := node as Hazard
		var falloff := _falloff(hazard.global_position, def.radius)
		if falloff > 0.0:
			hazard.shock(def.chain_pressure * falloff)
	for node in get_tree().get_nodes_in_group(Player.GROUP):
		var player := node as Player
		var reach := def.radius * 3.0
		player.add_shake(def.shake * _falloff(player.global_position, reach))
		var falloff := _falloff(player.global_position + Vector3.UP, def.radius)
		if falloff > 0.0:
			var away := (player.global_position + Vector3.UP - global_position).normalized()
			player.knockback((away + Vector3.UP * 0.3) * minf(def.impulse * falloff / 80.0, def.max_speed_change * 0.5))


func _physics_process(delta: float) -> void:
	_age += delta
	if _age > LINGER:
		queue_free()


## Crater and heat.
func _wreck(body: VoxelBody) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(global_position)
	body.carve_sphere(global_position, def.crater_radius)
	for i in def.crater_lumps:
		if not is_instance_valid(body) or body.is_queued_for_deletion():
			return
		var offset := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		body.carve_sphere(global_position + offset * def.crater_radius * rng.randf_range(0.6, 1.1),
				def.crater_radius * rng.randf_range(0.35, 0.6))
	if is_instance_valid(body) and not body.is_queued_for_deletion():
		body.apply_heat_sphere(global_position, def.heat_radius, def.heat)


func _push(body: PhysicsBody3D) -> void:
	var rigid := body as RigidBody3D
	if rigid == null or rigid.freeze or _pushed.has(rigid.get_instance_id()):
		return
	_pushed[rigid.get_instance_id()] = true
	var center := rigid.global_transform * rigid.center_of_mass
	var falloff := _falloff(center, def.radius)
	if falloff <= 0.0:
		return
	var away := center - global_position
	away = away.normalized() if away.length() > 0.01 else Vector3.UP
	var amount := minf(def.impulse * falloff, rigid.mass * def.max_speed_change)
	rigid.sleeping = false
	# Slightly off-center, so things tumble.
	var lever := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.05
	rigid.apply_impulse(away * amount, center - rigid.global_position + lever)


func _falloff(point: Vector3, reach: float) -> float:
	return clampf(1.0 - global_position.distance_to(point) / reach, 0.0, 1.0)


func _bodies_in(reach: float) -> Array[PhysicsBody3D]:
	var shape := SphereShape3D.new()
	shape.radius = reach
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = shape
	params.transform = Transform3D(Basis.IDENTITY, global_position)
	var out: Array[PhysicsBody3D] = []
	for hit in get_world_3d().direct_space_state.intersect_shape(params, MAX_RESULTS):
		var body := hit.collider as PhysicsBody3D
		if body != null and not out.has(body):
			out.append(body)
	return out
