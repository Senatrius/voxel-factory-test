class_name Blast
extends Node3D
## An explosion: blows a crater into voxel bodies, riddles them with fragments, breaks what is
## brittle into chunks, heats everything near it (things glow, thin parts melt, other hazards get
## closer to going off), pushes bodies away, shakes and pushes the player, and shows the fireball.
##
## Everything flies at once, on the frame of the bang. Working out the damage takes longer the
## more it hits, so that is spread over the next frames, nearest first, within a budget all blasts
## share; it is measured from where each body was when the blast hit it. The node lives for a
## moment afterwards to push pieces that break off a few frames later.
##
##   Blast.detonate(level, point, blast_def)

const EFFECT_SCENE_PATH := "res://world/hazards/effects/explosion.tscn"
## Seconds the blast keeps pushing pieces that break off the bodies it hit.
const LINGER := 1.0
const MAX_RESULTS := 1024
## Time all blasts together spend on damage per rendered frame (us). One body is always done.
const FRAME_BUDGET := 4000
## Speed (m/s) at which other hazards are set off, and how much later still they may go (s): a
## chain of bangs instead of one.
const SHOCK_SPEED := 60.0
const SHOCK_SPREAD := 0.12

## A body the blast hit, waiting for its damage.
class Target:
	var body: VoxelBody
	## The blast, in the body's space.
	var center := Vector3.ZERO
	var distance := 0.0
	## Fragments that hit it, in the body's space: [from, to].
	var fragments: Array[PackedVector3Array] = []

var def: BlastDef

static var _effect_scene: PackedScene
static var _budget_frame := -1
static var _budget_end := 0

## Bodies already pushed, by instance id.
var _pushed: Dictionary[int, bool] = {}
var _targets: Array[Target] = []
var _chunks_left := 0
var _age := 0.0
var _rng := RandomNumberGenerator.new()


## Sets off a blast at a world point. parent: where the effect and blast node live (the level).
static func detonate(parent: Node, point: Vector3, blast_def: BlastDef) -> Blast:
	var blast := Blast.new()
	blast.name = "Blast"
	blast.def = blast_def
	parent.add_child(blast)
	blast.global_position = point
	blast._go()
	return blast


## Whether some of the damage is still to be worked out.
func is_busy() -> bool:
	return not _targets.is_empty()


func _go() -> void:
	_rng.seed = hash(global_position)
	_chunks_left = def.max_chunks
	_show()
	var bodies := _bodies_in(def.radius)
	_find_targets(bodies)
	for body in bodies:
		_push(body)
	_shock_hazards()
	_hit_player()
	_work()


func _physics_process(delta: float) -> void:
	_age += delta
	_work()
	if _age > LINGER and _targets.is_empty():
		queue_free()


func _show() -> void:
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


## What gets damaged, and by what, while everything is still where the blast found it.
func _find_targets(bodies: Array[PhysicsBody3D]) -> void:
	var found: Dictionary[VoxelBody, Target] = {}
	var reach := maxf(maxf(def.crater_radius * 2.0, def.heat_radius), def.shatter_radius)
	for body in bodies:
		var voxels := body as VoxelBody
		if voxels == null or voxels.is_queued_for_deletion():
			continue
		voxels.piece_detached.connect(_push, CONNECT_REFERENCE_COUNTED)
		if voxels.indestructible or voxels.grid == null:
			continue
		var target := Target.new()
		target.body = voxels
		target.center = voxels.to_local(global_position)
		target.distance = target.center.distance_to(target.center.clamp(Vector3.ZERO, voxels.get_extent()))
		found[voxels] = target
	var space := get_world_3d().direct_space_state
	for i in def.fragments:
		var direction := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
		var end := global_position + direction * def.radius
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(global_position, end, PhysicsLayers.WORLD))
		var body := hit.get("collider") as VoxelBody
		if body != null and found.has(body):
			var target := found[body]
			target.fragments.append(PackedVector3Array([target.center, target.body.to_local(end)]))
	for target: Target in found.values():
		if target.distance < reach or not target.fragments.is_empty():
			_targets.append(target)
	_targets.sort_custom(func(a: Target, b: Target) -> bool: return a.distance < b.distance)


## Damages targets, nearest first, while there is time left in this frame.
func _work() -> void:
	if _targets.is_empty():
		return
	var fresh := Engine.get_process_frames() != _budget_frame
	if fresh:
		_budget_frame = Engine.get_process_frames()
		_budget_end = Time.get_ticks_usec() + FRAME_BUDGET
	while not _targets.is_empty() and (fresh or Time.get_ticks_usec() < _budget_end):
		fresh = false
		var target: Target = _targets.pop_front()
		if is_instance_valid(target.body) and not target.body.is_queued_for_deletion():
			_wreck(target)


func _wreck(target: Target) -> void:
	var body := target.body
	# Brittle things first: chunks fall apart along with the holes, not the other way round.
	if def.shatter_radius > 0.0 and _chunks_left > 0 and target.distance < def.shatter_radius:
		_chunks_left -= body.shatter(target.center, def.shatter_radius, def.chunk_size, _chunks_left, _rng)
	var holes := PackedVector4Array()
	if target.distance < def.crater_radius * 2.0 and def.crater_radius > 0.0:
		holes.append(_sphere(target.center, def.crater_radius))
		for i in def.crater_lumps:
			var offset := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)).normalized()
			holes.append(_sphere(target.center + offset * def.crater_radius * _rng.randf_range(0.6, 1.1),
					def.crater_radius * _rng.randf_range(0.35, 0.6)))
	for path in target.fragments:
		# The voxels themselves: the shape that stopped the ray may be simpler than they are.
		var hit := body.raycast_voxels(body.to_global(path[0]), body.to_global(path[1]))
		if not hit.is_empty():
			holes.append(_sphere(body.to_local(hit.position), def.fragment_radius * _rng.randf_range(0.6, 1.3)))
	body.carve_spheres(holes)
	if is_instance_valid(body) and not body.is_queued_for_deletion() and target.distance < def.heat_radius:
		body.apply_heat_sphere(body.to_global(target.center), def.heat_radius, def.heat)


static func _sphere(at: Vector3, radius: float) -> Vector4:
	return Vector4(at.x, at.y, at.z, radius)


func _shock_hazards() -> void:
	for node in get_tree().get_nodes_in_group(Hazard.GROUP):
		var hazard := node as Hazard
		var falloff := _falloff(hazard.global_position, def.radius)
		if falloff <= 0.0:
			continue
		var delay := hazard.global_position.distance_to(global_position) / SHOCK_SPEED + _rng.randf() * SHOCK_SPREAD
		var amount := def.chain_pressure * falloff
		# By id: it may be gone by then.
		var id := hazard.get_instance_id()
		get_tree().create_timer(delay, false, true).timeout.connect(func() -> void:
			var struck := instance_from_id(id) as Hazard
			if struck != null:
				struck.shock(amount))


func _hit_player() -> void:
	for node in get_tree().get_nodes_in_group(Player.GROUP):
		var player := node as Player
		player.add_shake(def.shake * _falloff(player.global_position, def.radius * 3.0))
		var falloff := _falloff(player.global_position + Vector3.UP, def.radius)
		if falloff > 0.0:
			var away := (player.global_position + Vector3.UP - global_position).normalized()
			player.knockback((away + Vector3.UP * 0.3) * minf(def.impulse * falloff / 80.0, def.max_speed_change * 0.5))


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
	var found: Dictionary[PhysicsBody3D, bool] = {}
	for hit in get_world_3d().direct_space_state.intersect_shape(params, MAX_RESULTS):
		var body := hit.collider as PhysicsBody3D
		if body != null:
			found[body] = true
	var out: Array[PhysicsBody3D] = []
	out.assign(found.keys())
	return out
