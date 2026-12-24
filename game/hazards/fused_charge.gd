class_name FusedCharge
extends ExplosiveHazard
## Something made to go off: a grenade, a napalm charge. arm() starts the fuse; until then it is
## as safe as a fuel can (heat, cuts and other blasts still set it off). Leaves nothing behind.

## Seconds from arm() to the bang.
@export var fuse := 2.6
## Armed, it also goes off when it hits something.
@export var burst_on_impact := false
## Sudden change of speed (m/s) that counts as hitting something.
@export var impact_speed := 2.5
## Left where it went off, e.g. a BurningSpill. Optional.
@export var leaves: PackedScene

var armed := false

var _left := 0.0
var _last_velocity := Vector3.ZERO


func arm() -> void:
	if armed or spent:
		return
	armed = true
	_left = fuse
	_last_velocity = body.linear_velocity


func save_state(_context: SaveContext) -> Dictionary:
	return {"armed": armed, "left": _left}


func load_state(state: Dictionary, _context: SaveContext) -> void:
	armed = state.get("armed", false)
	_left = state.get("left", fuse)


func _physics_process(delta: float) -> void:
	super(delta)
	if spent or not armed or not is_instance_valid(body):
		return
	_left -= delta
	var hit := burst_on_impact and body.linear_velocity.distance_to(_last_velocity) > impact_speed
	_last_velocity = body.linear_velocity
	if hit or _left <= 0.0:
		go_off()


func _go_off() -> void:
	var level := body.get_parent()
	var point := body.global_transform * body.center_of_mass
	# Gone before the blast looks at what is around it.
	body.wake_neighbours()
	body.collision_layer = 0
	body.collision_mask = 0
	body.visible = false
	body.queue_free()
	Blast.detonate(level, point, blast)
	if leaves != null:
		var left := leaves.instantiate() as Node3D
		level.add_child(left)
		left.global_position = point
