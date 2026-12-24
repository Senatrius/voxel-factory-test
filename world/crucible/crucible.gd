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
## Melting pays its melt value (Appraisal), gathered into small batches.

signal melted(mass_kg: float)

const GROUP := &"crucible"
## Seconds between payouts; melting money is gathered and paid in small batches so the
## floating "+$" text stays readable.
const PAYOUT_INTERVAL := 0.5
## Frames a piece may be missing from the zone before its state is dropped. Rebuilding a
## piece's collision shapes as it melts can briefly make the area report it as gone.
const FORGET_AFTER_FRAMES := 30
## Radiant heat and its reach once a piece has cooked for cook_time: enough to melt anything.
const COOKED_RADIANT_TARGET := 1.1
const COOKED_RADIANT_FALLOFF := 100.0
## Seconds the melt rate is smoothed over.
const MELT_RATE_SMOOTHING := 2.0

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

var _bath := VoxelBath.new()
## Pieces in the tank, by instance id.
var _occupants: Dictionary[int, Occupant] = {}
## Chunks waiting for this round of heating: piece instance ids (a piece may be gone by the
## time its turn comes) and chunk indices, side by side. Worked from the end.
var _work_ids := PackedInt64Array()
var _work_chunks := PackedInt32Array()
var _pending_value := 0.0
var _payout_timer := 0.0
## Everything melted here so far, and what it paid (after upgrades).
var total_melted_kg := 0.0
var total_earned := 0.0
## Slag the crucible has made (units, one per metal voxel melted).
var total_slag := 0
var _pending_slag := 0
## Recent melting speed (kg/s), smoothed over a few seconds.
var _melt_rate := 0.0
var _melted_this_tick := 0.0


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group(SaveContext.GROUP)


func get_surface_y() -> float:
	return global_position.y + surface_height


## How many loose pieces are in the tank, and their total mass (kg).
func get_piece_count() -> int:
	return _bodies_in_zone().size()


func get_load_kg() -> float:
	var total := 0.0
	for body in _bodies_in_zone():
		total += body.mass
	return total


## Melting speed (kg/s) over the last few seconds.
func get_melt_rate() -> float:
	return _melt_rate


## Heat output relative to the base crucible (the Crucible heat upgrade).
func get_heat_multiplier() -> float:
	return Upgrades.get_value(UpgradeId.CRUCIBLE_HEAT, 1.0)


func _physics_process(delta: float) -> void:
	if glow != null:
		glow.light_energy = 2.0 + sin(Time.get_ticks_msec() * 0.003) * 0.25
	_track_bodies()
	_heat_some_chunks()
	_apply_liquid_forces()
	_payout(delta)
	_melt_rate = lerpf(_melt_rate, _melted_this_tick / delta, 1.0 - exp(-delta / MELT_RATE_SMOOTHING))
	_melted_this_tick = 0.0


func _payout(delta: float) -> void:
	_payout_timer += delta
	if _payout_timer < PAYOUT_INTERVAL or (_pending_value <= 0.0 and _pending_slag <= 0):
		return
	_payout_timer = 0.0
	var spot := global_position + Vector3(randf_range(-0.2, 0.2), surface_height + 0.25, randf_range(-0.2, 0.2))
	if _pending_value > 0.0:
		total_earned += Wallet.earn(_pending_value, spot)
	if _pending_slag > 0:
		total_slag += _pending_slag
		Slag.add(_pending_slag, spot)
	_pending_value = 0.0
	_pending_slag = 0


## Loose voxel bodies inside the melt zone.
func _bodies_in_zone() -> Array[VoxelBody]:
	var out: Array[VoxelBody] = []
	for node in melt_zone.get_overlapping_bodies():
		var body := node as VoxelBody
		if body != null and not body.freeze:
			out.append(body)
	return out


## Polls the zone instead of trusting enter/exit signals (see FORGET_AFTER_FRAMES).
func _track_bodies() -> void:
	var present: Dictionary[int, bool] = {}
	var now := VoxelHeatField.now()
	for body in _bodies_in_zone():
		var id := body.get_instance_id()
		present[id] = true
		if _occupants.has(id):
			_occupants[id].missing_frames = 0
		else:
			_occupants[id] = Occupant.new(body, now)
	for id: int in _occupants.keys():
		if present.has(id):
			continue
		var occupant := _occupants[id]
		occupant.missing_frames += 1
		if occupant.missing_frames > FORGET_AFTER_FRAMES or instance_from_id(id) == null:
			_forget(id)


func _heat_some_chunks() -> void:
	if _work_ids.is_empty():
		_refill()
	var done := 0
	var now := VoxelHeatField.now()
	var heat_bonus := Upgrades.get_value(UpgradeId.CRUCIBLE_HEAT, 1.0)
	_bath.surface_y = get_surface_y()
	_bath.submerged_target = submerged_target
	_bath.depth_target = depth_target
	_bath.submerged_rate = submerged_rate * heat_bonus
	_bath.radiant_rate = radiant_rate * heat_bonus
	_bath.wetted_height = wetted_height
	while done < chunks_per_tick and not _work_ids.is_empty():
		var last := _work_ids.size() - 1
		var body := instance_from_id(_work_ids[last]) as VoxelBody
		var ci := _work_chunks[last]
		_work_ids.resize(last)
		_work_chunks.resize(last)
		if body == null or body.freeze or not body.is_inside_tree():
			continue
		var occupant: Occupant = _occupants.get(body.get_instance_id())
		var entered_at := occupant.entered_at if occupant != null else now
		var since: float = occupant.last_heated.get(ci, entered_at) if occupant != null else now
		var dt := clampf(now - since, 0.0, 0.5)
		if occupant != null:
			occupant.last_heated[ci] = now
		done += 1
		# The longer a piece has been in the tank, the hotter the air above the pool gets for it.
		var cooked := clampf((now - entered_at) / cook_time, 0.0, 1.0)
		_bath.radiant_target = lerpf(radiant_target, COOKED_RADIANT_TARGET, cooked)
		_bath.radiant_falloff = lerpf(radiant_falloff, COOKED_RADIANT_FALLOFF, cooked)
		var result := body.apply_bath_heat(ci, _bath, dt)
		if occupant != null:
			var sum := result.submerged_sum
			occupant.submerged[ci] = Vector4(result.submerged_count, sum.x, sum.y, sum.z)
		if result.melted.is_empty():
			continue
		var mass := result.melted.size() * body.get_voxel_mass()
		VoxelStats.melted_kg += mass
		total_melted_kg += mass
		_melted_this_tick += mass
		_pending_value += Appraisal.cells_value(body, result.melted)
		_pending_slag += Appraisal.slag_units(body, result.melted)
		melted.emit(mass)
		if body.solid_count == 0:
			VoxelStats.melted_pieces += 1


## Queues every solid chunk of every loose piece in the tank for one round of heating.
func _refill() -> void:
	var order: Array[Vector2i] = []
	var ids := PackedInt64Array()
	for body in _bodies_in_zone():
		ids.append(body.get_instance_id())
		for ci in body.get_solid_chunks():
			order.append(Vector2i(ids.size() - 1, ci))
	order.shuffle()
	for item in order:
		_work_ids.append(ids[item.x])
		_work_chunks.append(item.y)


## Buoyancy at the center of the submerged voxels, and thick-liquid damping.
func _apply_liquid_forces() -> void:
	var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
	for id: int in _occupants:
		var body := instance_from_id(id) as VoxelBody
		if body == null or not body.is_inside_tree():
			continue
		var occupant := _occupants[id]
		var count := 0.0
		var sum := Vector3.ZERO
		for v: Vector4 in occupant.submerged.values():
			count += v.x
			sum += Vector3(v.y, v.z, v.w)
		if count <= 0.0:
			body.linear_damp = occupant.original_damp.x
			body.angular_damp = occupant.original_damp.y
			continue
		body.linear_damp = liquid_damp
		body.angular_damp = liquid_angular_damp
		var center := body.to_global((sum / count + Vector3.ONE * 0.5) * body.voxel_size)
		var force := Vector3.UP * count * body.get_voxel_mass() * buoyancy * gravity
		body.apply_force(force, center - body.global_position)


func _forget(id: int) -> void:
	var body := instance_from_id(id) as VoxelBody
	if body != null:
		body.linear_damp = _occupants[id].original_damp.x
		body.angular_damp = _occupants[id].original_damp.y
	_occupants.erase(id)


## Its totals, and what it has melted but not paid out yet.
func save_state(_context: SaveContext) -> Dictionary:
	return {
		"melted_kg": total_melted_kg, "earned": total_earned, "slag": total_slag,
		"pending_value": _pending_value, "pending_slag": _pending_slag,
	}


func load_state(state: Dictionary, _context: SaveContext) -> void:
	total_melted_kg = state.get("melted_kg", 0.0)
	total_earned = state.get("earned", 0.0)
	total_slag = state.get("slag", 0)
	_pending_value = state.get("pending_value", 0.0)
	_pending_slag = state.get("pending_slag", 0)


## What the crucible remembers about one piece in the tank.
class Occupant:
	var entered_at: float
	var original_damp: Vector2
	## Physics frames the piece has been missing from the zone in a row.
	var missing_frames := 0
	## Per chunk: when it was last heated.
	var last_heated: Dictionary[int, float] = {}
	## Per chunk, from its last heating: Vector4(submerged count, sum x, sum y, sum z).
	var submerged: Dictionary[int, Vector4] = {}

	func _init(body: VoxelBody, now: float) -> void:
		entered_at = now
		original_damp = Vector2(body.linear_damp, body.angular_damp)
