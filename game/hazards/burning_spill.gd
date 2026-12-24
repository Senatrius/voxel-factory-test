class_name BurningSpill
extends Node3D
## Burning jelly: thrown out from this node's position as blobs that stick to whatever they hit
## and burn into it for a while. A blob whose footing has melted away creeps on to the nearest
## thing left within reach, and drops onto what is below when there is none. Fire sets off fuel cans and the like through their own heat.
##
## Blobs take turns: a few burn each physics step, so a big spill costs the same every frame.

@export var blobs := 30
## How far blobs fly (meters).
@export var spread := 3.4
@export var burn_time := 9.0
## Heat a blob gives per second at its middle (see VoxelBody.apply_heat_sphere), and how far it
## reaches (meters).
@export var heat := 2.6
@export var burn_radius := 0.2
## Seconds between two turns of the same blob.
@export var interval := 0.25
@export var flame: PackedScene

const FALL_SPEED := 5.0
## Things one blob heats at a time.
const MAX_BODIES := 6
## How far a blob creeps when its footing is gone (m), and how many ways it looks.
const CREEP := 0.45
const CREEP_TRIES := 10

class Blob:
	## What it sticks to (null: the ground), and where: in the body's space, or the world's.
	var body: VoxelBody
	var at := Vector3.ZERO
	## Where it was last, in the world.
	var point := Vector3.ZERO
	var left := 0.0
	var flame: Node3D

var _blobs: Array[Blob] = []
var _next := 0
var _turns := 0.0
var _query := PhysicsShapeQueryParameters3D.new()
var _reach := PhysicsShapeQueryParameters3D.new()

@onready var _light: OmniLight3D = $Light


func _ready() -> void:
	var sphere := SphereShape3D.new()
	sphere.radius = burn_radius
	_query.shape = sphere
	_query.collision_mask = PhysicsLayers.WORLD
	var wide := SphereShape3D.new()
	wide.radius = CREEP
	_reach.shape = wide
	_reach.collision_mask = PhysicsLayers.WORLD
	# Whoever makes it puts it in its place after adding it.
	_throw_out.call_deferred()


func get_blob_count() -> int:
	return _blobs.size()


func _physics_process(delta: float) -> void:
	if _turns < 0.0 or _blobs.is_empty():
		return
	var middle := Vector3.ZERO
	for i in range(_blobs.size() - 1, -1, -1):
		var blob := _blobs[i]
		blob.left -= delta
		if blob.left <= 0.0:
			_put_out(blob)
			_blobs.remove_at(i)
			continue
		if is_instance_valid(blob.body):
			blob.point = blob.body.to_global(blob.at)
		blob.flame.global_position = blob.flame.global_position.move_toward(blob.point, FALL_SPEED * delta) \
				if not is_instance_valid(blob.body) else blob.point
		middle += blob.point
	if _blobs.is_empty():
		_finish()
		return
	_light.global_position = middle / _blobs.size() + Vector3.UP * 0.8
	_light.light_energy = randf_range(2.2, 3.4) * minf(_blobs.size() / 8.0, 1.0)
	_turns += _blobs.size() * delta / interval
	while _turns >= 1.0:
		_turns -= 1.0
		_next = (_next + 1) % _blobs.size()
		_burn(_blobs[_next])


func _throw_out() -> void:
	var space := get_world_3d().direct_space_state
	var near := _things_near()
	for i in blobs:
		var direction := Vector3(randfn(0, 1), randfn(-0.2, 0.7), randfn(0, 1)).normalized()
		var end := global_position + direction * spread * sqrt(randf_range(0.05, 1.0))
		if i % 2 == 0 and not near.is_empty():
			# Half of it goes for something that burns rather than bare ground.
			var body: VoxelBody = near.pick_random()
			var inside := body.get_extent() * Vector3(randf(), randf(), randf())
			end = global_position + (body.to_global(inside) - global_position) * 1.3
		var hit := VoxelRaycast.cast(space, global_position, end, PhysicsLayers.WORLD)
		if hit.is_empty():
			hit = VoxelRaycast.cast(space, end, end + Vector3.DOWN * 6.0, PhysicsLayers.WORLD)
		if hit.is_empty() or hit.collider is Player:
			continue
		var blob := Blob.new()
		blob.left = burn_time * randf_range(0.6, 1.0)
		blob.flame = flame.instantiate()
		add_child(blob.flame)
		_stick(blob, hit)
		blob.flame.global_position = blob.point
		_blobs.append(blob)
	if _blobs.is_empty():
		_finish()


func _things_near() -> Array[VoxelBody]:
	var out: Array[VoxelBody] = []
	for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
		var body := node as VoxelBody
		if body == null or body.indestructible or body.is_queued_for_deletion():
			continue
		if body.to_global(body.get_extent() * 0.5).distance_to(global_position) < spread:
			out.append(body)
	return out


func _stick(blob: Blob, hit: Dictionary) -> void:
	blob.point = hit.position
	blob.body = hit.collider as VoxelBody
	if blob.body != null:
		blob.at = blob.body.to_local(blob.point)


func _burn(blob: Blob) -> void:
	_query.transform.origin = blob.point
	for hit in get_world_3d().direct_space_state.intersect_shape(_query, MAX_BODIES):
		var body := hit.collider as VoxelBody
		if body != null and not body.is_queued_for_deletion():
			body.apply_heat_sphere(blob.point, burn_radius, heat * interval, false)
	if blob.body == null and blob.point.y < 0.05:
		return
	if is_instance_valid(blob.body) and not blob.body.is_queued_for_deletion() and blob.body.has_solid_near(blob.point, 0.06):
		return
	if _creep(blob):
		return
	var below := VoxelRaycast.cast(get_world_3d().direct_space_state, blob.point, blob.point + Vector3.DOWN * 6.0, PhysicsLayers.WORLD)
	if not below.is_empty():
		_stick(blob, below)


## Moves on to the nearest thing that burns within CREEP. Asks the voxels themselves: the blob is
## often inside a body's simple shape (a car's hull), where physics rays see nothing of it.
func _creep(blob: Blob) -> bool:
	_reach.transform.origin = blob.point
	var best := {}
	var best_distance := INF
	for near in get_world_3d().direct_space_state.intersect_shape(_reach, MAX_BODIES):
		var body := near.collider as VoxelBody
		if body == null or body.indestructible or body.is_queued_for_deletion():
			continue
		for i in CREEP_TRIES:
			var direction := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized()
			var hit := body.raycast_voxels(blob.point, blob.point + direction * CREEP)
			if hit.is_empty() or blob.point.distance_to(hit.position) >= best_distance:
				continue
			best_distance = blob.point.distance_to(hit.position)
			best = hit
			best.collider = body
	if best.is_empty():
		return false
	_stick(blob, best)
	return true


func _put_out(blob: Blob) -> void:
	for particles: GPUParticles3D in blob.flame.find_children("*", "GPUParticles3D", true, false):
		particles.emitting = false
	get_tree().create_timer(1.5, false).timeout.connect(blob.flame.queue_free)


func _finish() -> void:
	_turns = -1.0
	_light.visible = false
	get_tree().create_timer(2.0, false).timeout.connect(queue_free)
