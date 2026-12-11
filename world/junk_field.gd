class_name JunkField
extends Node3D
## Keeps an area stocked with small random junk, so there is always something within reach.
## Spawns are spread over frames; new junk drops in as old junk is used up.

@export var presets: Array[VoxelBodyPreset] = []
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

var _spawned: Array[VoxelBody] = []
var _timer := 0.0
var _initial_left := 0


func _ready() -> void:
	_initial_left = target_count
	_prewarm_weathering()


## Weathering a variant takes tens of milliseconds; do all of them while the scene loads
## instead of as hitches the first time each one spawns.
func _prewarm_weathering() -> void:
	for preset in presets:
		if preset != null and preset.weathering != null:
			for variant in preset.weathering.variants:
				preset.weathering.apply(preset.source, variant)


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
	var preset := _pick_preset()
	if preset == null:
		return
	var spot := _find_spot()
	if not spot.is_finite():
		return
	var body := preset.create_body()
	var extent := Vector3(body.grid.size) * body.voxel_size
	get_parent().add_child(body, true)
	var yaw := Basis(Vector3.UP, randf() * TAU)
	var lift := drop_height if drop else 0.02
	# Place by bottom center.
	body.global_transform = Transform3D(yaw, spot + Vector3.UP * lift - yaw * Vector3(extent.x * 0.5, 0.0, extent.z * 0.5))
	_spawned.append(body)
	if preset.loot != null:
		preset.loot.spawn_inside(body)


func _pick_preset() -> VoxelBodyPreset:
	var total := 0.0
	for p in presets:
		total += p.weight
	var roll := randf() * total
	for p in presets:
		roll -= p.weight
		if roll <= 0.0:
			return p
	return presets.back() if not presets.is_empty() else null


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
		if ok:
			return spot
	return Vector3.INF


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
