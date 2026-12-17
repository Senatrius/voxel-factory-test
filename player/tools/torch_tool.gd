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

## Voxels melted this tick. cells: grid indices in body (see VoxelBody.apply_heat); point and
## normal: where the flame hits the surface.
signal melted(body: VoxelBody, cells: PackedInt32Array, point: Vector3, normal: Vector3)

## Nothing is heated beyond this distance (meters).
@export var max_range := 2.6
## Power (y, 0..1) against distance as a fraction of max_range (x, 0..1). Empty: full power to
## half of range, about a third at three quarters, zero at max_range.
@export var power_falloff: Curve
## Heat per second given to a cold voxel at the center at full power (1 = melting point).
## A body's heat_resistance divides this.
@export var heat_rate := 3.0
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

## Put away (another tool is out): the torch doesn't fire.
var holstered := false

## Current power, 0..1 (0 when not firing or nothing in range).
var power := 0.0
## Status line for the HUD.
var hint := ""

# Values after upgrades; the exported ones are the base.
var _heat_rate := 0.0
var _range := 0.0
var _radius := 0.0
var _spread := 0.0
var _shape := SphereShape3D.new()

@onready var _light: OmniLight3D = $Light
@onready var _sparks: CPUParticles3D = $Sparks


func _ready() -> void:
	if power_falloff == null:
		power_falloff = _default_falloff()
	_shape.radius = flame_radius
	_light.light_energy = 0.0
	_sparks.emitting = false
	_apply_upgrades(&"")
	Upgrades.changed.connect(_apply_upgrades)


func _physics_process(delta: float) -> void:
	power = 0.0
	var hit: Hit = null
	var pointing := screen_pointer != null and screen_pointer.is_pointing()
	if Input.is_action_pressed(InputActions.TORCH) and not pointing and not holstered:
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
	if power <= 0.0:
		return
	var normal := hit.normal
	# Start the flame half a voxel inside the surface and follow the aim from there.
	var entry := hit.position - normal * body.voxel_size * 0.5
	var pt := VoxelProfile.begin()
	var cells := body.apply_heat(entry, -global_basis.z, flame_depth, _heat_rate * power, delta, _radius, _spread)
	VoxelProfile.end(&"torch.apply_heat", pt)
	if not cells.is_empty():
		pt = VoxelProfile.begin()
		melted.emit(body, cells, hit.position, normal)
		VoxelProfile.end(&"torch.melted_signal", pt)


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
	_radius = Upgrades.get_value(UpgradeId.FLAME_WIDTH, heat_radius_voxels)
	_spread = heat_spread_voxels * _radius / heat_radius_voxels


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
