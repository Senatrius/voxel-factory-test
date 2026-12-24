class_name GasTankHazard
extends ExplosiveHazard
## A pressurised gas cylinder. Heat it and it blows (see ExplosiveHazard). Cut into it instead and
## the gas escapes through the hole as a burning jet: the jet pushes the tank around like a
## rocket and cuts whatever it plays on, until the gas runs out. A tank already under pressure
## when it is breached (burst_pressure, by default as soon as it warns) blows instead. So: a quick
## cut close up makes a rocket, slow heating from further away makes a bang.

## Shown at the hole while the jet burns; its -Z points along the jet.
@export var jet_scene: PackedScene
## Push of the jet on the tank (N).
@export var jet_thrust := 900.0
@export var jet_duration := 5.0
## How far the flame reaches (meters) and how hot it is where it hits (heat per second).
@export var jet_length := 1.0
@export var jet_heat := 4.0
## Pressure at which a breach ends in an explosion instead of a jet.
@export_range(0.0, 1.0) var burst_pressure := 0.3

var _jet: Node3D
var _jet_left := 0.0
## Hole position and jet direction in the body's local space.
var _jet_origin := Vector3.ZERO
var _jet_direction := Vector3.UP


func is_jetting() -> bool:
	return _jet_left > 0.0


func _on_breach(point: Vector3, outward: Vector3) -> void:
	if is_jetting():
		return
	if pressure >= burst_pressure:
		super(point, outward)
		return
	_jet_left = jet_duration
	_jet_origin = body.to_local(point)
	_jet_direction = (body.global_basis.inverse() * outward).normalized()
	if jet_scene != null:
		_jet = jet_scene.instantiate()
		body.add_child(_jet)
		_jet.transform = Transform3D(_basis_looking(_jet_direction), _jet_origin)


func _physics_process(delta: float) -> void:
	super(delta)
	if not is_jetting() or not is_instance_valid(body) or body.is_queued_for_deletion():
		return
	_jet_left -= delta
	var origin := body.to_global(_jet_origin)
	var direction := (body.global_basis * _jet_direction).normalized()
	if not body.freeze:
		body.apply_force(-direction * jet_thrust, origin - body.global_position)
	_burn(origin, direction, delta)
	if _jet_left <= 0.0:
		# Out of gas: nothing left to burst.
		spent = true
		if is_instance_valid(_jet):
			_jet.queue_free()


## The flame cuts like a torch where it plays on something.
func _burn(origin: Vector3, direction: Vector3, delta: float) -> void:
	var query := PhysicsRayQueryParameters3D.create(origin + direction * 0.05, origin + direction * jet_length)
	query.exclude = [body.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var target := hit.get("collider") as VoxelBody
	if target == null:
		return
	var falloff := 1.0 - origin.distance_to(hit.position) / jet_length
	target.apply_heat(hit.position, direction, 0.06, jet_heat * falloff, delta, 2.5, 1.5)


## A basis whose -Z points along `direction`.
static func _basis_looking(direction: Vector3) -> Basis:
	var up := Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	return Basis.looking_at(direction, up)


func save_state(context: SaveContext) -> Dictionary:
	var state := super(context)
	if is_jetting():
		state.spent = true
	return state
