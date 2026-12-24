class_name JunkField
extends Node3D
## Keeps an area stocked with small random junk, so there is always something within reach.
## Spawns are spread over frames; new junk drops in as old junk is used up.

## What to spawn, and how often each kind comes up.
@export var table: SpawnTable
@export var target_count := 16
@export var inner_radius := 0.6
@export var outer_radius := 2.8
## Seconds between refills while below target_count.
@export var respawn_interval := 2.5
## Height above the field that new junk drops from.
@export var drop_height := 0.4
## Nothing spawns within clear_radius of these (e.g. the crucible, the player start).
@export var keep_clear: Array[Node3D] = []
@export var clear_radius := 1.0
@export var min_spacing := 0.45
## Junk isn't put where something fixed (an anchored prop, a console, a wall) is within this distance of
## the spot, so it doesn't spawn inside one.
@export var fixture_clearance := 0.45

var _spawned: Array[VoxelBody] = []
var _timer := 0.0
var _initial_left := 0


func _ready() -> void:
	add_to_group(SaveContext.GROUP)
	_initial_left = target_count
	if table != null:
		# Weathering a variant takes tens of milliseconds: do it while the scene loads instead of
		# as hitches the first time each one spawns.
		table.prewarm()


func _physics_process(delta: float) -> void:
	_prune()
	if _initial_left > 0:
		# Initial stock: one per frame, so starting the scene doesn't hitch.
		_initial_left -= 1
		_spawn_one(false)
		return
	_timer -= delta
	if _timer <= 0.0 and _spawned.size() < target_count:
		_timer = respawn_interval
		_spawn_one(true)


## Which junk lying about is its own, so a save made with the field cleared loads as cleared.
func save_state(context: SaveContext) -> Dictionary:
	_prune()
	var ids := PackedInt32Array()
	for item in _spawned:
		if not item.is_queued_for_deletion():
			ids.append(context.id_of(item))
	return {"junk": ids, "initial_left": _initial_left, "timer": _timer}


func load_state(state: Dictionary, context: SaveContext) -> void:
	_initial_left = state.get("initial_left", 0)
	_timer = state.get("timer", respawn_interval)
	_spawned.clear()
	for id: int in state.get("junk", PackedInt32Array()):
		var item := context.body_of(id)
		if item != null:
			_spawned.append(item)


## Forgets junk that was melted, freed or carried out of the field.
func _prune() -> void:
	var alive: Array[VoxelBody] = []
	for i in _spawned.size():
		var item: Variant = _spawned[i]
		if is_instance_valid(item) and _in_field(item as VoxelBody):
			alive.append(item as VoxelBody)
	_spawned = alive


func _in_field(body: VoxelBody) -> bool:
	var flat := body.global_position - global_position
	flat.y = 0.0
	return flat.length() < outer_radius + 1.5


func _spawn_one(drop: bool) -> void:
	var preset := table.pick() if table != null else null
	if preset == null:
		return
	var spot := _find_spot()
	if not spot.is_finite():
		return
	var lift := drop_height if drop else 0.02
	var placement := Transform3D(Basis(Vector3.UP, randf() * TAU), spot + Vector3.UP * lift)
	_spawned.append(preset.spawn(get_parent(), placement))


func _find_spot() -> Vector3:
	for attempt in 24:
		var angle := randf() * TAU
		var radius := sqrt(randf_range(inner_radius * inner_radius, outer_radius * outer_radius))
		var spot := global_position + Vector3(cos(angle), 0.0, sin(angle)) * radius
		var ok := true
		for node in keep_clear:
			if node != null and _flat_distance(node.global_position, spot) < clear_radius:
				ok = false
				break
		if ok:
			for body in _spawned:
				if _flat_distance(body.global_transform * body.center_of_mass, spot) < min_spacing:
					ok = false
					break
		if ok and _near_fixture(spot):
			ok = false
		if ok:
			return spot
	return Vector3.INF


## Whether a frozen VoxelBody or a wall is within fixture_clearance of the spot (checked up to waist
## height, above the floor).
func _near_fixture(spot: Vector3) -> bool:
	var sphere := SphereShape3D.new()
	sphere.radius = fixture_clearance
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, spot + Vector3.UP * (fixture_clearance + 0.05))
	# Cables don't count: junk may lie across them (nothing collides with them).
	query.collision_mask = PhysicsLayers.WORLD
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 16):
		var body := hit.collider as VoxelBody
		if hit.collider is StaticBody3D or (body != null and body.freeze):
			return true
	return false


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
