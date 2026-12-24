class_name SlagBeads
extends Node3D
## Glowing beads of slag thrown off by the torch. They burst out of the cut, bounce and cool a
## little, then fly to the collector (the player) and pay out when they reach it: money, and
## slag (Slag autoload), one unit per metal voxel melted.
## All beads are simulated here and drawn with one MultiMesh.
##
## Listens to the torch's melted signal. With no torch or collector set, uses the player's.

signal collected(value: float)

## The torch whose cuts throw beads.
@export var torch: TorchTool
## Where beads fly to.
@export var collector: Node3D
## Slag value as a multiple of the melted voxels' melt value (before the Slag recovery upgrade).
## Above 1 so cutting itself pays noticeably; the crucible still earns far more per minute.
@export var slag_fraction := 3.0
## At most this many beads per torch tick, so a wide flame doesn't flood the screen.
@export var max_beads_per_tick := 6
## Height above the collector's origin that beads aim for.
@export var collect_height := 1.1
@export var max_beads := 400
## Seconds a bead tumbles before it starts flying to the collector.
@export var settle_time := 0.45
@export var home_acceleration := 45.0
@export var max_speed := 14.0
@export var collect_radius := 0.5
@export var bead_size := 0.024
@export_flags_3d_physics var ground_mask := 1

var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _age := PackedFloat32Array()
var _value := PackedFloat32Array()
var _units := PackedInt32Array()
var _ground := PackedFloat32Array()
var _multimesh: MultiMesh


func _ready() -> void:
	add_to_group(SaveContext.GROUP)
	_connect_to_player.call_deferred()
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * bead_size
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	mesh.material = material
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = mesh
	_multimesh.instance_count = max_beads
	_multimesh.visible_instance_count = 0
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = _multimesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Beads travel everywhere; never cull the batch by its (stale) bounds.
	instance.custom_aabb = AABB(Vector3.ONE * -1000.0, Vector3.ONE * 2000.0)
	instance.top_level = true
	add_child(instance)


func get_count() -> int:
	return _pos.size()


## Beads still in the air: only what they are worth is saved, and paid when the save loads.
func save_state(_context: SaveContext) -> Dictionary:
	var value := 0.0
	var units := 0
	for i in _pos.size():
		value += _value[i]
		units += _units[i]
	return {"value": value, "units": units}


func load_state(state: Dictionary, _context: SaveContext) -> void:
	Wallet.earn(state.get("value", 0.0))
	Slag.add(state.get("units", 0))


func _connect_to_player() -> void:
	var player := get_tree().get_first_node_in_group(Player.GROUP) as Player
	if torch == null and player != null:
		torch = player.torch
	if collector == null:
		collector = player
	if torch != null:
		torch.melted.connect(_on_torch_melted)


func _on_torch_melted(body: VoxelBody, cells: PackedInt32Array, point: Vector3, normal: Vector3) -> void:
	var value := Appraisal.cells_value(body, cells) * Upgrades.get_value(UpgradeId.SLAG_RECOVERY, slag_fraction)
	var count := mini(cells.size(), max_beads_per_tick)
	spawn(point, normal, count, value / count, Appraisal.slag_units(body, cells))


## Throws `count` beads out of a surface at origin, worth value_each when collected and
## carrying `units` of slag between them.
func spawn(origin: Vector3, normal: Vector3, count: int, value_each: float, units := 0) -> void:
	var ground_y := _find_ground(origin)
	@warning_ignore("integer_division")
	var units_each := units / maxi(count, 1)
	var units_extra := units - units_each * maxi(count, 1)
	for i in count:
		var bead_units := units_each + (1 if i < units_extra else 0)
		if _pos.size() >= max_beads:
			# Too many in flight: pay out directly rather than lose anything.
			Wallet.earn(value_each)
			Slag.add(bead_units)
			continue
		var spray := Vector3(randf_range(-0.9, 0.9), randf_range(0.3, 1.4), randf_range(-0.9, 0.9))
		var direction := (normal * 1.2 + spray).normalized()
		_pos.append(origin + normal * 0.02)
		_vel.append(direction * randf_range(1.0, 3.2))
		_age.append(randf_range(0.0, 0.1))
		_value.append(value_each)
		_units.append(bead_units)
		_ground.append(ground_y)


# Beads are only drawn (no physics), so they move once per rendered frame: smooth on any refresh
# rate, and not several times a frame when the physics catches up after a slow one.
func _process(delta: float) -> void:
	var pt := VoxelProfile.begin()
	_step(minf(delta, 0.05))
	VoxelProfile.end(&"slag", pt)


func _step(delta: float) -> void:
	if _pos.is_empty():
		_multimesh.visible_instance_count = 0
		return
	var gravity := Vector3.DOWN * 9.8
	var target := (collector.global_position if collector != null else Vector3.ZERO) + Vector3.UP * collect_height
	var paid := 0.0
	var units := 0
	var i := 0
	while i < _pos.size():
		var age := _age[i] + delta
		_age[i] = age
		var pos := _pos[i]
		var vel := _vel[i]
		if age < settle_time:
			vel += gravity * delta
			pos += vel * delta
			if pos.y < _ground[i] + bead_size * 0.5:
				pos.y = _ground[i] + bead_size * 0.5
				vel = Vector3(vel.x * 0.55, absf(vel.y) * 0.35, vel.z * 0.55)
		else:
			var to_target := target - pos
			var distance := to_target.length()
			if distance < collect_radius:
				paid += _value[i]
				units += _units[i]
				_remove(i)
				continue
			# Steer towards the collector, harder the longer it has been flying.
			var desired := to_target / distance * max_speed
			vel = vel.move_toward(desired, home_acceleration * (1.0 + age) * delta)
			pos += vel * delta
		_pos[i] = pos
		_vel[i] = vel
		i += 1

	if paid > 0.0:
		Wallet.earn(paid)
		collected.emit(paid)
	if units > 0:
		Slag.add(units)
	_update_multimesh()


func _remove(i: int) -> void:
	var last := _pos.size() - 1
	_pos[i] = _pos[last]
	_vel[i] = _vel[last]
	_age[i] = _age[last]
	_value[i] = _value[last]
	_units[i] = _units[last]
	_ground[i] = _ground[last]
	_pos.resize(last)
	_vel.resize(last)
	_age.resize(last)
	_value.resize(last)
	_units.resize(last)
	_ground.resize(last)


func _update_multimesh() -> void:
	var count := _pos.size()
	_multimesh.visible_instance_count = count
	for i in count:
		var age := _age[i]
		# White-hot when thrown, cooling to orange; brighter again as it streaks to the player.
		var heat := clampf(1.0 - age / 0.8, 0.0, 1.0)
		var color := Color(4.0, 1.2 + heat * 2.0, 0.25 + heat * 1.2)
		if age > settle_time:
			color = Color(3.0, 1.6, 0.4)
		var spin := Basis.from_euler(Vector3(age * 9.0, age * 7.0, 0.0))
		_multimesh.set_instance_transform(i, Transform3D(spin, _pos[i]))
		_multimesh.set_instance_color(i, color)


func _find_ground(origin: Vector3) -> float:
	var query := PhysicsRayQueryParameters3D.create(origin + Vector3.UP * 0.05, origin + Vector3.DOWN * 5.0, ground_mask)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return (hit.position as Vector3).y if not hit.is_empty() else origin.y - 5.0
