class_name Crucible
extends Node3D
## A tank of molten metal. Loose VoxelBodies that fall in are not deleted: the pool melts them.
##
## - Above the surface, radiant heat makes pieces glow without melting them.
## - Below it, each voxel's heat climbs towards a target that rises with depth, so the bottom
##   of a piece melts first.
## - The pool is denser than the pieces (buoyancy from the submerged voxels), so they float with
##   their bottom in the melt. As the bottom melts away the piece shrinks into the pool.
## Heating is spread over frames: a few chunks per physics tick, shared by all pieces.

signal melted(mass_kg: float)

## Seconds between payouts; melting money is gathered and paid in small batches so the
## floating "+$" text stays readable.
const PAYOUT_INTERVAL := 0.5

@export var melt_zone: Area3D
@export var glow: OmniLight3D
## Height of the pool surface above this node's origin (meters).
@export var surface_height := 0.35

@export_group("Heat")
## Heat target just below the surface (1 = melting point).
@export var submerged_target := 1.15
## Extra heat target for every meter below the surface.
@export var depth_target := 3.0
## How quickly submerged voxels approach their target (per second, before heat_resistance).
@export var submerged_rate := 0.45
## Heat target just above the surface. Below 1, so it only glows.
@export var radiant_target := 0.65
## How quickly radiant heat fades with height above the surface (meters).
@export var radiant_falloff := 0.3
@export var radiant_rate := 0.4
## Pieces sitting in the tank above the surface (on a pile, wedged on the rim) heat towards
## melting over this many seconds, so nothing in the crucible can stall it.
@export var cook_time := 12.0
## Voxels this far above the surface still melt like submerged ones (the melt creeps up the
## sides), so thin floating scraps finish melting.
@export var wetted_height := 0.025
## Chunks heated per physics tick, shared by every piece in the tank.
@export var chunks_per_tick := 3

@export_group("Liquid")
## Liquid density as a multiple of the piece's own density. Above 1 pieces float with 1/buoyancy
## of their volume submerged; as the bottom melts away they sink into the pool from the top.
## Below 1 they sink to the bottom.
@export_range(0.0, 3.0) var buoyancy := 1.6
## Damping on pieces that are partly submerged (thick liquid).
@export var liquid_damp := 12.0
@export var liquid_angular_damp := 4.0

## Frames a piece may be missing from the zone before its state is dropped. Rebuilding a
## piece's collision shapes as it melts can briefly make the area report it as gone.
const FORGET_AFTER_FRAMES := 30

var _work: Array[Array] = []
var _last_heated: Dictionary[String, float] = {}
var _entered_at: Dictionary[int, float] = {}
var _original_damp: Dictionary[int, Vector2] = {}
## Per body id: per chunk, Vector4(submerged count, sum x, sum y, sum z) from the last visit.
var _submerged: Dictionary[int, Dictionary] = {}
var _missing_frames: Dictionary[int, int] = {}
var _pending_value := 0.0
var _payout_timer := 0.0


func get_surface_y() -> float:
	return global_position.y + surface_height


func _physics_process(delta: float) -> void:
	if glow != null:
		glow.light_energy = 2.0 + sin(Time.get_ticks_msec() * 0.003) * 0.25
	_track_bodies()
	_heat_some_chunks()
	_apply_liquid_forces()
	_payout(delta)


func _payout(delta: float) -> void:
	_payout_timer += delta
	if _payout_timer < PAYOUT_INTERVAL or _pending_value <= 0.0:
		return
	_payout_timer = 0.0
	var spot := global_position + Vector3(randf_range(-0.2, 0.2), surface_height + 0.25, randf_range(-0.2, 0.2))
	Wallet.earn(_pending_value, spot)
	_pending_value = 0.0


## Polls the zone instead of trusting enter/exit signals (see FORGET_AFTER_FRAMES).
func _track_bodies() -> void:
	var present: Dictionary[int, bool] = {}
	for node in melt_zone.get_overlapping_bodies():
		var body := node as VoxelBody
		if body == null or body.freeze:
			continue
		var id := body.get_instance_id()
		present[id] = true
		_missing_frames.erase(id)
		if not _submerged.has(id):
			_entered_at[id] = VoxelHeatField.now()
			_original_damp[id] = Vector2(body.linear_damp, body.angular_damp)
			_submerged[id] = {}
	for id: int in _submerged.keys():
		if present.has(id):
			continue
		var missing: int = _missing_frames.get(id, 0) + 1
		_missing_frames[id] = missing
		if missing > FORGET_AFTER_FRAMES or instance_from_id(id) == null:
			_forget(id)


func _heat_some_chunks() -> void:
	if _work.is_empty():
		_refill()
	var done := 0
	var now := VoxelHeatField.now()
	var heat_bonus := Upgrades.get_value(&"crucible_heat", 1.0)
	while done < chunks_per_tick and not _work.is_empty():
		var item: Array = _work.pop_back()
		var body := item[0] as VoxelBody
		if not is_instance_valid(body) or body.freeze or not body.is_inside_tree():
			continue
		var id := body.get_instance_id()
		var ci: int = item[1]
		var key := "%d:%d" % [id, ci]
		var since: float = _last_heated.get(key, _entered_at.get(id, now))
		var dt := clampf(now - since, 0.0, 0.5)
		_last_heated[key] = now
		done += 1
		var cooked := clampf((now - _entered_at.get(id, now)) / cook_time, 0.0, 1.0)
		var radiant := lerpf(radiant_target, 1.1, cooked)
		var falloff := lerpf(radiant_falloff, 100.0, cooked)
		var result := body.apply_crucible_heat(ci, get_surface_y(), submerged_target, depth_target,
				submerged_rate * heat_bonus, radiant, falloff, radiant_rate * heat_bonus,
				dt, wetted_height)
		if _submerged.has(id):
			var sum: Vector3 = result[2]
			_submerged[id][ci] = Vector4(result[1], sum.x, sum.y, sum.z)
		var count: int = result[0]
		if count > 0:
			var mass := count * body.get_voxel_mass()
			VoxelStats.melted_kg += mass
			_pending_value += count * body.get_voxel_value()
			melted.emit(mass)
			if body.solid_count == 0:
				VoxelStats.melted_pieces += 1


## Queues every solid chunk of every loose piece in the tank for one round of heating.
func _refill() -> void:
	for node in melt_zone.get_overlapping_bodies():
		var body := node as VoxelBody
		if body == null or body.freeze:
			continue
		for ci in body.get_solid_chunks():
			_work.append([body, ci])
	_work.shuffle()


## Buoyancy at the center of the submerged voxels, and thick-liquid damping.
func _apply_liquid_forces() -> void:
	var gravity := ProjectSettings.get_setting("physics/3d/default_gravity", 9.8) as float
	for id: int in _submerged:
		var body := instance_from_id(id) as VoxelBody
		if body == null or not body.is_inside_tree():
			continue
		var count := 0.0
		var sum := Vector3.ZERO
		var chunks: Dictionary = _submerged[id]
		for ci: int in chunks:
			var v: Vector4 = chunks[ci]
			count += v.x
			sum += Vector3(v.y, v.z, v.w)
		var original: Vector2 = _original_damp[id]
		if count <= 0.0:
			body.linear_damp = original.x
			body.angular_damp = original.y
			continue
		body.linear_damp = liquid_damp
		body.angular_damp = liquid_angular_damp
		var center := body.to_global((sum / count + Vector3.ONE * 0.5) * body.voxel_size)
		var force := Vector3.UP * count * body.get_voxel_mass() * buoyancy * gravity
		body.apply_force(force, center - body.global_position)


func _forget(id: int) -> void:
	var body := instance_from_id(id) as VoxelBody
	if body != null and _original_damp.has(id):
		body.linear_damp = _original_damp[id].x
		body.angular_damp = _original_damp[id].y
	_entered_at.erase(id)
	_original_damp.erase(id)
	_submerged.erase(id)
	_missing_frames.erase(id)
	var prefix := "%d:" % id
	for key: String in _last_heated.keys():
		if key.begins_with(prefix):
			_last_heated.erase(key)
