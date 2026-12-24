class_name TorchTool
extends Node3D
## Cutting torch. While the torch action is held, heats the VoxelBody in front of the nozzle;
## voxels melt away once they reach melting point. Sits under the camera and aims along -Z.
##
## Power depends on distance: full within arm's reach (including junk at your feet), dropping
## off quickly (power_falloff), nothing past max_range. Heat goes into a soft spot, so
## neighbours warm up too and cut faster afterwards.
##
## The torch only cuts, and works while the GrabTool holds something. What melting is worth is up
## to listeners of `melted` (SlagBeads).
##
## Tips (`tips`, TorchTip) change how it cuts; the tool mode action (R) switches to the next one
## the player owns. A strip tip fires a row of shallow beams instead of the round flame; the
## rotate action (Q) turns the strip between horizontal and vertical.

## Voxels melted this tick. cells: grid indices in body (see VoxelBody.apply_heat); point and
## normal: where the flame hits the surface.
signal melted(body: VoxelBody, cells: PackedInt32Array, point: Vector3, normal: Vector3)
signal tip_changed(tip: TorchTip)
signal strip_turned(vertical: bool)

## Seconds the strip takes to turn a quarter.
const STRIP_TURN_TIME := 0.12
## Longest stretch of heating done in one go (seconds; see _physics_process).
const MAX_HEAT_STEP := 0.1

## Nothing is heated beyond this distance (meters).
@export var max_range := 2.6
## Power (y, 0..1) against distance as a fraction of max_range (x, 0..1). Empty: full power to
## half of range, about a third at three quarters, zero at max_range.
@export var power_falloff: Curve
## Heat per second given to a cold voxel at the center at full power (1 = melting point).
## A body's heat_resistance divides this.
@export var heat_rate := 4.5
## Radius of the heated region around the flame axis, and how quickly heat fades away from the
## axis, in voxels.
@export var heat_radius_voxels := 2.0
@export var heat_spread_voxels := 1.0
## How far past the surface the flame keeps heating (meters). Lets it cut through thick plate
## and thin fins that run along the flame instead of across it.
@export var flame_depth := 0.1
## Thickness of the flame for hit detection, so it keeps catching the edges of a hole it made.
@export var flame_radius := 0.03
@export_flags_3d_physics var collision_mask := PhysicsLayers.WORLD | PhysicsLayers.CABLES
## Body ignored by the flame, usually the player.
@export var ignore: CollisionObject3D
## While this points at a screen, the torch button clicks the screen instead and the torch stays
## off.
@export var screen_pointer: ScreenPointer
## Tips in switching order; the first is the default. Empty: a standard tip.
@export var tips: Array[TorchTip] = []

## Put away (another tool is out): the torch doesn't fire.
var holstered := false

## Whether the flame burns.
var firing := false
## Current power, 0..1 (0 when not firing or nothing in range).
var power := 0.0
## Status line for the HUD.
var hint := ""

# Values after upgrades; the exported ones are the base.
var _heat_rate := 0.0
var _range := 0.0
## Share of the heat that salvage parts take (on top of the tip's part_heat).
var _part_care := 1.0
var _shape := SphereShape3D.new()
var _tip_index := 0
var _beam_mesh := ImmediateMesh.new()
var _beam_material := StandardMaterial3D.new()
# Strip hits this frame, for the beam line: Vector3 points on the surface.
var _strip_points := PackedVector3Array()
var _strip_vertical := false
# Current angle of the strip around the aim (0 = horizontal), easing to the target.
var _strip_angle := 0.0
# Part heat arrays for apply_heat, per tags (bodies of one preset share them) and part_heat.
var _part_heat_cache: Dictionary[Vector2i, PackedFloat32Array] = {}
# Heating is done once per rendered frame: physics steps the engine runs to catch up after a
# slow frame add their time here, for the next frame's heating.
var _heated_frame := -1
var _owed_delta := 0.0

@onready var _light: OmniLight3D = $Light
@onready var _sparks: CPUParticles3D = $Sparks
@onready var _beam: MeshInstance3D = $Beam


func _ready() -> void:
	if tips.is_empty():
		tips.append(TorchTip.new())
	if power_falloff == null:
		power_falloff = _default_falloff()
	_beam_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beam_material.vertex_color_use_as_albedo = true
	_beam_material.no_depth_test = false
	_beam_material.disable_fog = true
	_beam.mesh = _beam_mesh
	_beam.material_override = _beam_material
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Unlocks.revoked.connect(func(_id: StringName) -> void: _keep_tip_available())
	_shape.radius = flame_radius
	_light.light_energy = 0.0
	_sparks.emitting = false
	_apply_upgrades(&"")
	Upgrades.changed.connect(_apply_upgrades)


func _unhandled_input(event: InputEvent) -> void:
	if holstered:
		return
	if event.is_action_pressed(InputActions.TOOL_MODE) and next_tip():
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(InputActions.ROTATE_TOOL) and turn_strip():
		get_viewport().set_input_as_handled()


## Turns a strip tip between horizontal and vertical. False if the tip has no strip to turn.
func turn_strip() -> bool:
	var tip := get_tip()
	if not tip.is_strip() or not tip.rotatable:
		return false
	_strip_vertical = not _strip_vertical
	strip_turned.emit(_strip_vertical)
	return true


## Whether the strip is vertical (or turning there).
func is_strip_vertical() -> bool:
	return _strip_vertical


## The strip's direction across the view right now (world, unit), turning included.
func get_strip_axis() -> Vector3:
	return (global_basis.x * cos(_strip_angle) + global_basis.y * sin(_strip_angle)).normalized()


## The tip in use.
func get_tip() -> TorchTip:
	return tips[_tip_index]


## Tips the player can switch to (owned or needing nothing), in order.
func get_available_tips() -> Array[TorchTip]:
	var out: Array[TorchTip] = []
	for tip in tips:
		if Unlocks.has(tip.unlock):
			out.append(tip)
	return out


## Switches to the next available tip. False if there is no other.
func next_tip() -> bool:
	for step in range(1, tips.size()):
		var index := (_tip_index + step) % tips.size()
		if Unlocks.has(tips[index].unlock):
			_set_tip(index)
			return true
	return false


## Uses `tip` if it is in tips and available. False otherwise.
func use_tip(tip: TorchTip) -> bool:
	var index := tips.find(tip)
	if index < 0 or not Unlocks.has(tip.unlock):
		return false
	_set_tip(index)
	return true


func _set_tip(index: int) -> void:
	if index == _tip_index:
		return
	_tip_index = index
	tip_changed.emit(get_tip())


func _keep_tip_available() -> void:
	if not Unlocks.has(get_tip().unlock):
		_set_tip(0)


func _physics_process(delta: float) -> void:
	# After a slow frame the engine runs several physics steps in a row to catch up; heating (and
	# the rebuilds it causes) in each would make that frame slower still. So heat once per
	# rendered frame, with the time of the steps in between: the same heat, a fraction of the work.
	var frame := Engine.get_process_frames()
	if frame == _heated_frame:
		_owed_delta += delta
		return
	_heated_frame = frame
	delta = minf(delta + _owed_delta, MAX_HEAT_STEP)
	_owed_delta = 0.0
	power = 0.0
	_strip_points.clear()
	var target_angle := PI * 0.5 if _strip_vertical else 0.0
	_strip_angle = move_toward(_strip_angle, target_angle, PI * 0.5 / STRIP_TURN_TIME * delta)
	var hit: Hit = null
	var pointing := screen_pointer != null and screen_pointer.is_pointing()
	firing = Input.is_action_pressed(InputActions.TORCH) and not pointing and not holstered
	if get_tip().is_strip():
		if firing:
			_fire_strip(delta)
		else:
			hint = ""
			_update_strip_effects([])
		return
	_update_beam()
	if firing:
		var pt := VoxelProfile.begin()
		hit = _cast()
		VoxelProfile.end(&"torch.cast", pt)
		if hit == null:
			hint = "Torch: nothing in range"
		else:
			power = power_falloff.sample_baked(clampf(hit.distance / _range, 0.0, 1.0))
	else:
		hint = ""
	var body := hit.collider as VoxelBody if hit != null else null
	if body != null and body.indestructible:
		power = 0.0
	_update_effects(hit)
	if hit == null:
		return

	if body == null:
		hint = "Torch: not cuttable"
		return
	if body.indestructible:
		hint = "Torch: can't cut this"
		return
	hint = "Torch %d%%" % roundi(power * 100.0)
	if get_available_tips().size() > 1:
		hint += "  ·  %s" % get_tip().display_name
	if power <= 0.0:
		return
	var normal := hit.normal
	var tip := get_tip()
	# Start the flame half a voxel inside the surface and follow the aim from there.
	var entry := hit.position - normal * body.voxel_size * 0.5
	var pt := VoxelProfile.begin()
	var cells := body.apply_heat(entry, -global_basis.z, flame_depth * tip.flame_depth,
			_heat_rate * tip.heat_multiplier * power, delta, heat_radius_voxels * tip.flame_width,
			heat_spread_voxels * tip.flame_width, _part_heat_for(body, tip.part_heat * _part_care))
	VoxelProfile.end(&"torch.apply_heat", pt)
	if not cells.is_empty():
		pt = VoxelProfile.begin()
		melted.emit(body, cells, hit.position, normal)
		VoxelProfile.end(&"torch.melted_signal", pt)


## A row of parallel beams across the view (TorchTip strip): each finds its own surface and
## heats a shallow spot there, so the strip follows a curved or stepped surface. Melted voxels
## are reported once per body per tick.
func _fire_strip(delta: float) -> void:
	var tip := get_tip()
	var space := get_world_3d().direct_space_state
	var direction := -global_basis.z
	var right := get_strip_axis()
	var exclude: Array[RID] = []
	if ignore != null:
		exclude.append(ignore.get_rid())
	var count := maxi(tip.strip_rays, 2)
	var hits: Array[Dictionary] = []
	for i in count:
		var from := global_position + right * ((float(i) / (count - 1) - 0.5) * tip.strip_width)
		var pr := VoxelProfile.begin()
		var ray := VoxelRaycast.cast(space, from, from + direction * _range, collision_mask, exclude)
		VoxelProfile.end(&"cast.voxel_ray", pr)
		if not ray.is_empty():
			ray["distance"] = from.distance_to(ray.position)
			hits.append(ray)
	if hits.is_empty():
		hint = "Torch: nothing in range"
		_update_strip_effects([])
		return
	# Per body: melted cells, summed points and normals, beams. Each body's beams are one group of
	# edits, so the body is rebuilt once a tick, not once a beam.
	var melted_by: Dictionary[VoxelBody, Array] = {}
	var cuttable := false
	var blocked := ""
	# The beam line goes through the hits in strip order; heating goes body by body.
	for ray in hits:
		var body := ray.collider as VoxelBody
		if body == null:
			blocked = "Torch: not cuttable"
		elif body.indestructible:
			blocked = "Torch: can't cut this"
		else:
			_strip_points.append(ray.position + ray.normal * 0.003)
			cuttable = true
	var by_body := hits.duplicate()
	by_body.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.collider.get_instance_id() < b.collider.get_instance_id())
	var editing: VoxelBody = null
	for ray: Dictionary in by_body:
		var body := ray.collider as VoxelBody
		if body == null or body.indestructible:
			continue
		var beam_power := power_falloff.sample_baked(clampf(ray.distance / _range, 0.0, 1.0))
		power = maxf(power, beam_power)
		if beam_power <= 0.0:
			continue
		if body != editing:
			if editing != null and is_instance_valid(editing):
				editing.end_edits()
			editing = body
			body.begin_edits()
		var entry: Vector3 = ray.position - ray.normal * body.voxel_size * 0.5
		var pt := VoxelProfile.begin()
		var cells := body.apply_heat(entry, direction, body.voxel_size * tip.depth_voxels,
				_heat_rate * tip.heat_multiplier * beam_power, delta, tip.heat_radius_voxels,
				tip.heat_spread_voxels, _part_heat_for(body, tip.part_heat * _part_care))
		VoxelProfile.end(&"torch.apply_heat", pt)
		if not melted_by.has(body):
			melted_by[body] = [PackedInt32Array(), Vector3.ZERO, Vector3.ZERO, 0]
		var entry_data: Array = melted_by[body]
		entry_data[0].append_array(cells)
		entry_data[1] += ray.position
		entry_data[2] += ray.normal
		entry_data[3] += 1
	if editing != null and is_instance_valid(editing):
		editing.end_edits()
	if not cuttable:
		hint = blocked
		_update_strip_effects([])
		return
	hint = "Torch %d%%  ·  %s, %s" % [roundi(power * 100.0), tip.display_name,
			"vertical" if _strip_vertical else "horizontal"]
	_update_strip_effects(hits)
	for body: VoxelBody in melted_by:
		var data: Array = melted_by[body]
		var cells: PackedInt32Array = data[0]
		if cells.is_empty() or not is_instance_valid(body):
			continue
		var pt := VoxelProfile.begin()
		melted.emit(body, cells, data[1] / data[3], (data[2] as Vector3).normalized())
		VoxelProfile.end(&"torch.melted_signal", pt)


## The per-part heat array for a body: part_heat on its salvage parts. Empty when 1.
func _part_heat_for(body: VoxelBody, part_heat: float) -> PackedFloat32Array:
	if part_heat >= 1.0 or body.tags == null:
		return PackedFloat32Array()
	var key := Vector2i(body.tags.get_instance_id(), roundi(part_heat * 1000.0))
	if not _part_heat_cache.has(key):
		if _part_heat_cache.size() > 64:
			_part_heat_cache.clear()
		_part_heat_cache[key] = VoxelBody.part_heat_scale(Appraisal.salvage_slots(body), part_heat)
	return _part_heat_cache[key]


func _update_strip_effects(hits: Array) -> void:
	var active := power > 0.0 and not _strip_points.is_empty()
	_sparks.emitting = active
	_update_beam()
	if not active:
		_light.light_energy = 0.0
		return
	@warning_ignore("integer_division")
	var middle: Dictionary = hits[hits.size() / 2]
	var normal: Vector3 = middle.normal
	_sparks.global_position = middle.position + normal * 0.01
	_sparks.direction = normal
	_sparks.initial_velocity_max = lerpf(1.0, 3.0, power)
	_light.global_position = middle.position + normal * 0.08
	_light.light_energy = randf_range(1.2, 2.0) * power


## The strip's bright line along the surface where its beams land (nothing for the round flame).
func _update_beam() -> void:
	_beam_mesh.clear_surfaces()
	if _strip_points.size() < 2:
		return
	var color := get_tip().beam_color * (0.6 + 0.6 * power)
	_beam_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for p in _strip_points:
		_beam_mesh.surface_set_color(color)
		_beam_mesh.surface_add_vertex(p)
	_beam_mesh.surface_end()


static func _default_falloff() -> Curve:
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 1.0))
	curve.add_point(Vector2(0.5, 1.0), 0.0, -3.5)
	curve.add_point(Vector2(0.75, 0.35), -1.8, -1.0)
	curve.add_point(Vector2(1.0, 0.0), 0.0, 0.0)
	return curve


func _apply_upgrades(_id: StringName) -> void:
	_heat_rate = Upgrades.get_value(UpgradeId.TORCH_POWER, heat_rate)
	_range = Upgrades.get_value(UpgradeId.TORCH_RANGE, max_range)
	_part_care = Upgrades.get_value(UpgradeId.PART_CARE, 1.0)


## Where the flame meets something: null when nothing is in range. Sees voxels, not collision
## shapes (VoxelRaycast): a moving body collides as one simple shape, larger than its voxels.
## A ray gives the exact contact; a thin sphere swept along the aim catches what the ray just
## misses (an edge, a rod beside the line), checked against the voxels near the contact.
func _cast() -> Hit:
	var space := get_world_3d().direct_space_state
	var from := global_position
	var direction := -global_basis.z
	var motion := direction * _range
	var exclude: Array[RID] = []
	if ignore != null:
		exclude.append(ignore.get_rid())
	var pr := VoxelProfile.begin()
	var ray := VoxelRaycast.cast(space, from, from + motion, collision_mask, exclude)
	VoxelProfile.end(&"cast.voxel_ray", pr)

	# The sweep only has to find what the ray just missed, nearer than what the ray hit: sweeping
	# a long (upgraded) flame's whole reach through a pile cost about 1 ms a frame.
	if not ray.is_empty():
		motion = direction * minf(_range, from.distance_to(ray.position) + flame_radius * 2.0)
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _shape
	params.collision_mask = collision_mask
	for attempt in VoxelRaycast.MAX_BODIES:
		params.transform = Transform3D(Basis.IDENTITY, from)
		params.motion = motion
		params.exclude = exclude
		pr = VoxelProfile.begin()
		var fractions := space.cast_motion(params)
		VoxelProfile.end(&"cast.sweep", pr)
		if fractions.is_empty() or fractions[1] >= 1.0:
			break
		var contact_center := from + motion * fractions[1]
		var reach := from.distance_to(contact_center) + flame_radius * 2.0
		params.transform.origin = contact_center + direction * flame_radius * 0.5
		params.motion = Vector3.ZERO
		pr = VoxelProfile.begin()
		var info := space.get_rest_info(params)
		VoxelProfile.end(&"cast.rest_info", pr)
		if info.is_empty():
			break
		var collider := instance_from_id(info.collider_id)
		# The ray's hit wins when it is about as near, or on the same body (deeper in its shape,
		# where the voxels are: into an open drum).
		if not ray.is_empty() and (from.distance_to(ray.position) <= reach or ray.collider == collider):
			break
		var point: Vector3 = info.point
		var body := collider as VoxelBody
		pr = VoxelProfile.begin()
		var near := body == null or body.has_solid_near(point, flame_radius * 1.5)
		VoxelProfile.end(&"cast.solid_near", pr)
		if not near:
			# Only the body's shape is here, not its voxels: look past it.
			exclude.append(body.get_rid())
			continue
		return Hit.new(collider, point, info.normal, from.distance_to(point))
	if ray.is_empty():
		return null
	return Hit.new(ray.collider, ray.position, ray.normal, from.distance_to(ray.position))


func _update_effects(hit: Hit) -> void:
	var active := power > 0.0 and hit != null and hit.collider is VoxelBody
	_sparks.emitting = active
	if not active:
		_light.light_energy = 0.0
		return
	var normal := hit.normal
	_sparks.global_position = hit.position + normal * 0.01
	_sparks.direction = normal
	_sparks.initial_velocity_max = lerpf(1.0, 3.0, power)
	_light.global_position = hit.position + normal * 0.08
	_light.light_energy = randf_range(1.2, 2.2) * power


## Where the flame touches a surface.
class Hit:
	var collider: Object
	var position: Vector3
	var normal: Vector3
	var distance: float

	func _init(p_collider: Object, p_position: Vector3, p_normal: Vector3, p_distance: float) -> void:
		collider = p_collider
		position = p_position
		normal = p_normal
		distance = p_distance
