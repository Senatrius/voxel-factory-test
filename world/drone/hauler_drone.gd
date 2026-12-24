class_name HaulerDrone
extends Node3D
## A drone that hauls loose metal scrap into the crucible. Made at the fabricator (Blueprint
## `deploys`); activate() starts it where the finished item stood on the plate.
##
## It has no physics of its own: it flies by steering its position, always cruising
## cruise_height above whatever is under it (and under the next stretch ahead), climbing first
## when something taller comes up. With nothing to do it drifts about near the crucible. Every
## SCAN_INTERVAL it looks for the nearest piece that is_haulable() within search_radius of the
## crucible, flies over it, comes down and locks a tractor beam onto it. A held piece stays a
## rigid body but collides with nothing (layers off, no gravity) and is steered by its velocity
## to hang under the drone, turned so its longest side is upright; over the crucible the drone
## lets it go, collision back on, and it drops in and melts like anything the player drops in.
## Drones never chase a piece another one has claimed.
##
## Visuals come from the blueprint's voxels (the same cubes the fabricator printed): the body,
## and the rotor blades (the voxels of BLADE_PART) as four spinning rotors. Tilt into the
## motion, yaw towards it and a hover bob are done in code on the Visual node.

signal state_changed(state: State)
signal locked_on(body: VoxelBody)
signal delivered(body: VoxelBody)

enum State { INACTIVE, LIFTING_OFF, IDLE, APPROACH, LOCKING, CARRYING, DROPPING }

const GROUP := &"drones"
const SCAN_INTERVAL := 0.5
## The part the rotor blades belong to in the model (spun as rotors).
const BLADE_PART := preload("res://data/parts/rotor_blade.tres")
## Seconds a piece the drone gave up on is left alone.
const BLACKLIST_SECONDS := 20.0
## Pieces that drones have claimed (instance id -> drone), so two never chase one.
static var _claimed: Dictionary[int, HaulerDrone] = {}

## Its model: set by activate() from the fabricator's blueprint (the blueprint refers to this
## scene, so the scene can't refer back to it).
@export var blueprint: Blueprint

@export_group("Work")
## How far from the crucible it looks for scrap (meters).
@export var search_radius := 25.0
## Heaviest piece it lifts (kg); for now what the player can lift.
@export var max_lift_kg := 40.0
## A piece must fit into the crucible end-first: its two smaller sides at most this (meters).
@export var max_fit := 0.7
## Longest piece it carries (hanging upright).
@export var max_length := 1.4
## Seconds it may spend reaching one piece before giving up on it.
@export var give_up_seconds := 15.0

@export_group("Flight")
## Height kept above whatever is underneath (meters); a carried piece's bottom counts.
@export var cruise_height := 1.8
@export var max_speed := 4.5
@export var carry_speed := 3.0
@export var acceleration := 5.0
@export var climb_speed := 2.2
## Half the drone's width, for checking what is under it.
@export var footprint_radius := 0.22
## Seconds of travel ahead that are checked for taller things.
@export var lookahead_seconds := 0.8
## How far its idle drifting goes from its waiting spot.
@export var idle_radius := 1.6
## Waiting spot: this far from the crucible, towards where it was made.
@export var idle_offset := 2.2

@export_group("Beam")
## Height of the emitter above a piece's top while locking on.
@export var beam_height := 0.9
## Gap between the emitter and a carried piece's top.
@export var hang_gap := 0.12
## Seconds the beam takes to lift a piece up to the drone.
@export var lock_time := 0.9
## A carried piece's bottom is let go this high above the crucible's rim.
@export var drop_height := 0.35

@export_group("Look")
@export var tilt_degrees := 16.0
@export var rotor_speed := 45.0

var state := State.INACTIVE
var velocity := Vector3.ZERO

var _target: VoxelBody
var _blacklist: Dictionary[int, float] = {}
var _scan_timer := 0.0
var _crucible: Crucible
var _idle_center := Vector3.ZERO
var _idle_point := Vector3.ZERO
var _idle_timer := 0.0
var _lift_from := Vector3.ZERO
var _lock_timer := 0.0
var _state_timer := 0.0
# The carried piece's collision and gravity, put back when it is let go.
var _saved_layer := 0
var _saved_mask := 0
var _saved_gravity := 1.0
var _carry_axis := 1
# Half the carried piece's width across (upright), for checking what is under it.
var _carry_radius := 0.0
var _yaw := 0.0
var _tilt := Vector2.ZERO
var _smoothed_accel := Vector3.ZERO
var _rotors: Array[Node3D] = []
var _time := 0.0
var _delivered_count := 0

@onready var _visual: Node3D = $Visual
@onready var _body_voxels: MultiMeshInstance3D = $Visual/Body
@onready var _beam: MeshInstance3D = $Beam
@onready var _beam_light: OmniLight3D = $BeamLight
@onready var _emitter: Node3D = $Visual/Emitter
@onready var _rotor_sound: MachineSound = $Rotors


func _ready() -> void:
	add_to_group(GROUP)
	_beam.visible = false
	_beam_light.light_energy = 0.0
	if blueprint != null:
		_make_visuals()
	tree_exiting.connect(_on_exiting)


## Starts work: lifts off from where it is (the fabricator's plate) and goes to work.
func activate(from_blueprint: Blueprint = null) -> void:
	if from_blueprint != null and from_blueprint != blueprint:
		blueprint = from_blueprint
		_make_visuals()
	# The root keeps no rotation; the model's turn is the Visual's yaw, so it matches the plate.
	_yaw = global_basis.get_euler().y
	global_basis = Basis.IDENTITY
	_apply_visual(0.0)
	_crucible = _find_crucible()
	_idle_center = _waiting_spot()
	_lift_from = global_position
	_set_state(State.LIFTING_OFF)


## The piece it is going for or carrying, or null.
func get_target() -> VoxelBody:
	return _target if is_instance_valid(_target) else null


## Whether it is carrying a piece now.
func is_carrying() -> bool:
	return (state == State.CARRYING or state == State.DROPPING or state == State.LOCKING) and get_target() != null


func get_delivered_count() -> int:
	return _delivered_count


## Seconds in the current state.
func get_state_time() -> float:
	return _state_timer


func get_state_name() -> String:
	return State.keys()[state]


## Whether a drone would pick up `body`: a loose metal piece at rest, light enough, that fits
## the crucible, not hot (being worked on), held, seated in a container, a container, a hazard,
## something to pocket, or a freed salvage part, and not already in the crucible or parts bin.
func is_haulable(body: VoxelBody) -> bool:
	if body == null or not is_instance_valid(body) or body.is_queued_for_deletion() or not body.is_inside_tree():
		return false
	if body.freeze or body.anchored or body.indestructible or body.hand_driven:
		return false
	if body.collision_layer & PhysicsLayers.WORLD == 0 or body.solid_count == 0:
		return false
	if body.mass > max_lift_kg or body.linear_velocity.length() > 0.3:
		return false
	if body.heat.is_hot() or body.is_fracturing():
		return false
	var extent := body.get_extent()
	var sides := [extent.x, extent.y, extent.z]
	sides.sort()
	if sides[1] > max_fit or sides[2] > max_length:
		return false
	if ContainerContents.is_attached(body) or ContainerContents.is_container(body):
		return false
	if Hazard.find_on(body) != null or body.get_node_or_null("Collectible") != null:
		return false
	if Appraisal.is_salvaged(body) or Appraisal.slag_in(body) <= 0.0:
		return false
	if _crucible != null and _crucible.melt_zone.overlaps_body(body):
		return false
	for bin: PartsBin in get_tree().get_nodes_in_group(PartsBin.GROUP):
		if bin.get_items().has(body):
			return false
	return true


func _physics_process(delta: float) -> void:
	if state == State.INACTIVE:
		return
	_time += delta
	_state_timer += delta
	match state:
		State.LIFTING_OFF:
			_lifting_off()
		State.IDLE:
			_idle(delta)
		State.APPROACH:
			_approach()
		State.LOCKING:
			_locking(delta)
		State.CARRYING:
			_carrying()
		State.DROPPING:
			_dropping()
	if is_carrying():
		_steer_piece()
	_update_beam()
	_animate(delta)


func _lifting_off() -> void:
	var goal := _lift_from + Vector3(0.0, 1.0, 0.0)
	_fly_to(goal, max_speed * 0.4, false, get_physics_process_delta_time())
	if global_position.distance_to(goal) < 0.1:
		_set_state(State.IDLE)


func _idle(delta: float) -> void:
	_idle_timer -= delta
	if _idle_timer <= 0.0 or _flat(global_position).distance_to(_flat(_idle_point)) < 0.2:
		var angle := randf() * TAU
		_idle_point = _idle_center + Vector3(cos(angle), 0.0, sin(angle)) * randf_range(0.3, idle_radius)
		_idle_timer = randf_range(2.5, 5.0)
	_fly_to(_idle_point, max_speed * 0.25, true, delta)
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = SCAN_INTERVAL
		var found := _find_target()
		if found != null:
			_claim(found)
			_set_state(State.APPROACH)


func _approach() -> void:
	var delta := get_physics_process_delta_time()
	if not _target_ok():
		_drop_target(false)
		return
	if _state_timer > give_up_seconds:
		_drop_target(true)
		return
	var top := _piece_top(_target)
	var flat_distance := _flat(global_position).distance_to(_flat(top))
	if flat_distance > 0.25:
		_fly_to(top, max_speed, true, delta)
		return
	# Over it: come down to beam height (never lower than clear of what is under the drone).
	var goal := top + Vector3(0.0, beam_height, 0.0)
	_fly_to(goal, max_speed * 0.5, false, delta)
	if global_position.distance_to(goal) < 0.15 and velocity.length() < 0.5:
		_lock()


func _locking(delta: float) -> void:
	if not _target_ok(true):
		_drop_target(false)
		return
	_lock_timer += delta
	_fly_to(global_position, 0.5, false, delta)
	var hang := _hang_point()
	if _lock_timer >= lock_time and _piece_center(_target).distance_to(hang) < 0.08:
		_set_state(State.CARRYING)
	elif _lock_timer > lock_time * 4.0:
		# It won't come up (snagged on something?): let it go and leave it.
		_release(true)


func _carrying() -> void:
	if not _target_ok(true):
		_drop_target(false)
		return
	if _crucible == null:
		_release(true)
		return
	var over := _crucible.global_position
	_fly_to(over, carry_speed, true, get_physics_process_delta_time())
	if _flat(global_position).distance_to(_flat(over)) < 0.12:
		_set_state(State.DROPPING)


func _dropping() -> void:
	if not _target_ok(true):
		_drop_target(false)
		return
	var over := _crucible.global_position
	# _fly_to keeps it clear of anything already piled up in the crucible.
	var goal := Vector3(over.x, _crucible_rim() + drop_height + _hang_depth(), over.z)
	_fly_to(goal, carry_speed * 0.4, false, get_physics_process_delta_time())
	var settled := global_position.distance_to(goal) < 0.08 and velocity.length() < 0.25
	var piece_over := _flat(_piece_center(_target)).distance_to(_flat(over)) < 0.12
	if settled and piece_over:
		var piece := _target
		_release(false)
		_delivered_count += 1
		delivered.emit(piece)
	elif _state_timer > give_up_seconds:
		_release(true)


# --- Pieces -----------------------------------------------------------------------------------

func _find_target() -> VoxelBody:
	if _crucible == null:
		return null
	var home := _crucible.global_position
	var now := _time
	var best: VoxelBody = null
	var best_distance := INF
	var r2 := search_radius * search_radius
	for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
		var body := node as VoxelBody
		if body == null or body.freeze:
			continue
		var id := body.get_instance_id()
		if _claimed.has(id) or _blacklist.get(id, -1.0) > now:
			continue
		if _flat(body.global_position).distance_squared_to(_flat(home)) > r2:
			continue
		var distance := body.global_position.distance_squared_to(global_position)
		if distance >= best_distance or not is_haulable(body):
			continue
		best = body
		best_distance = distance
	return best


func _claim(body: VoxelBody) -> void:
	_target = body
	_claimed[body.get_instance_id()] = self


func _unclaim() -> void:
	if is_instance_valid(_target):
		_claimed.erase(_target.get_instance_id())
	else:
		for id: int in _claimed.keys():
			if _claimed[id] == self:
				_claimed.erase(id)
	_target = null


## Still worth going for (or, while carrying, still there and not grabbed or cut apart).
func _target_ok(carrying := false) -> bool:
	if not is_instance_valid(_target) or _target.is_queued_for_deletion() or _target.solid_count == 0:
		return false
	if carrying:
		return not _target.hand_driven and not _target.freeze
	return is_haulable(_target)


## Gives up on the target (blacklisting it if asked) and goes back to looking.
func _drop_target(blacklist: bool) -> void:
	if is_carrying():
		_release(blacklist)
		return
	if blacklist and is_instance_valid(_target):
		_blacklist[_target.get_instance_id()] = _time + BLACKLIST_SECONDS
	_unclaim()
	_set_state(State.IDLE)


func _lock() -> void:
	_saved_layer = _target.collision_layer
	_saved_mask = _target.collision_mask
	_saved_gravity = _target.gravity_scale
	_target.collision_layer = 0
	_target.collision_mask = 0
	_target.gravity_scale = 0.0
	_target.sleeping = false
	var extent := _target.get_extent()
	_carry_axis = 0 if extent.x >= extent.y and extent.x >= extent.z else (1 if extent.y >= extent.z else 2)
	var across := [extent.x, extent.y, extent.z]
	across.remove_at(_carry_axis)
	# Half the diagonal across, so any turn about the beam is covered.
	_carry_radius = Vector2(across[0], across[1]).length() * 0.5
	_lock_timer = 0.0
	_set_state(State.LOCKING)
	locked_on.emit(_target)


## Lets the carried piece go: collision and gravity back, moving with the drone.
func _release(blacklist: bool) -> void:
	var piece := _target
	if is_instance_valid(piece):
		piece.collision_layer = _saved_layer
		piece.collision_mask = _saved_mask
		piece.gravity_scale = _saved_gravity
		piece.linear_velocity = velocity
		piece.angular_velocity *= 0.2
		piece.sleeping = false
		if blacklist:
			_blacklist[piece.get_instance_id()] = _time + BLACKLIST_SECONDS
	_unclaim()
	_set_state(State.IDLE)
	_scan_timer = 1.0


## Steers the carried piece by its velocity: its centre to the hang point under the emitter,
## its longest side upright.
func _steer_piece() -> void:
	var piece := _target
	var to := _hang_point() - _piece_center(piece)
	var pull := clampf(_lock_timer / maxf(lock_time, 0.01), 0.15, 1.0) if state == State.LOCKING else 1.0
	piece.linear_velocity = (velocity + to * 8.0 * pull).limit_length(8.0)
	var up_axis := piece.global_basis[_carry_axis].normalized()
	if up_axis.dot(Vector3.UP) < 0.0:
		up_axis = -up_axis
	var axis := up_axis.cross(Vector3.UP)
	var angle := asin(clampf(axis.length(), 0.0, 1.0))
	var spin := axis.normalized() * angle * 5.0 * pull if axis.length() > 0.001 else Vector3.ZERO
	# Keep its yaw still (no spinning around the beam).
	piece.angular_velocity = spin.limit_length(6.0)
	piece.sleeping = false


func _piece_center(piece: VoxelBody) -> Vector3:
	return piece.to_global(piece.center_of_mass)


## World point on top of a piece (its bounds' highest point over its centre).
func _piece_top(piece: VoxelBody) -> Vector3:
	var box := piece.global_transform * AABB(Vector3.ZERO, piece.get_extent())
	var center := _piece_center(piece)
	return Vector3(center.x, box.end.y, center.z)


## How far a carried piece hangs below the drone's root (its bottom, when upright).
func _hang_depth() -> float:
	if not is_instance_valid(_target):
		return 0.0
	return hang_gap + _target.get_extent()[_carry_axis]


func _hang_point() -> Vector3:
	var length := _target.get_extent()[_carry_axis] if is_instance_valid(_target) else 0.0
	return _emitter.global_position - Vector3(0.0, hang_gap + length * 0.5, 0.0)


# --- Flight -----------------------------------------------------------------------------------

## Steers towards goal: at cruise height over what is below (cruise) or to goal's own height.
func _fly_to(goal: Vector3, speed: float, cruise: bool, delta: float) -> void:
	var target_y := goal.y
	var lowest := _ground_under(global_position) + 0.25 + (_hang_depth() if is_carrying() else 0.0)
	if cruise:
		target_y = _cruise_y(goal)
	target_y = maxf(target_y, lowest)
	var to := _flat(goal) - _flat(global_position)
	var distance := to.length()
	var want := Vector3.ZERO
	if distance > 0.001:
		want = to / distance * minf(speed, distance * 1.6)
	# Too low for the way ahead: climb first, move on slowly.
	var short := target_y - global_position.y
	if short > 0.3:
		want *= clampf(1.0 - (short - 0.3), 0.15, 1.0)
	want.y = clampf(short * 2.5, -climb_speed, climb_speed)
	var accel := acceleration * delta
	var flat_velocity := Vector3(velocity.x, 0.0, velocity.z).move_toward(Vector3(want.x, 0.0, want.z), accel)
	var vertical := move_toward(velocity.y, want.y, accel * 2.0)
	var before := velocity
	velocity = Vector3(flat_velocity.x, vertical, flat_velocity.z)
	global_position += velocity * delta
	_smoothed_accel = _smoothed_accel.lerp((velocity - before) / maxf(delta, 0.0001), 1.0 - exp(-delta * 8.0))


## Cruise height for the way to goal: above the highest thing under the drone, a little ahead
## along its motion and towards goal, plus what it carries.
func _cruise_y(goal: Vector3) -> float:
	var here := global_position
	var ahead := here + Vector3(velocity.x, 0.0, velocity.z) * lookahead_seconds
	var toward := here + (_flat(goal) - _flat(here)).limit_length(1.5)
	var ground := maxf(_ground_under(here), maxf(_ground_under(ahead), _ground_under(toward)))
	return ground + cruise_height + (_hang_depth() if is_carrying() else 0.0)


## Highest thing under the drone's footprint at point (or the carried piece's, if wider): its
## centre and four corners.
func _ground_under(point: Vector3) -> float:
	var r := maxf(footprint_radius, _carry_radius if is_carrying() else 0.0)
	var highest := _ground_below(point)
	for offset: Vector3 in [Vector3(r, 0, r), Vector3(-r, 0, r), Vector3(r, 0, -r), Vector3(-r, 0, -r)]:
		highest = maxf(highest, _ground_below(point + offset))
	return highest


## Height of whatever is under point (the floor, a prop's top), ignoring the carried piece.
func _ground_below(point: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	var from := Vector3(point.x, maxf(point.y, 0.0) + 8.0, point.z)
	var query := PhysicsRayQueryParameters3D.create(from, Vector3(point.x, -2.0, point.z), PhysicsLayers.WORLD)
	var hit := space.intersect_ray(query)
	return hit.position.y if not hit.is_empty() else 0.0


func _crucible_rim() -> float:
	var shape := _crucible.melt_zone.get_child(0) as CollisionShape3D
	var box := shape.shape as BoxShape3D if shape != null else null
	var half := box.size.y * 0.5 if box != null else 0.5
	return shape.global_position.y + half if shape != null else _crucible.global_position.y + 1.0


func _find_crucible() -> Crucible:
	var best: Crucible = null
	var best_distance := INF
	for node in get_tree().get_nodes_in_group(Crucible.GROUP):
		var crucible := node as Crucible
		var distance := crucible.global_position.distance_squared_to(global_position)
		if distance < best_distance:
			best = crucible
			best_distance = distance
	return best


func _waiting_spot() -> Vector3:
	if _crucible == null:
		return global_position
	var away := _flat(global_position) - _flat(_crucible.global_position)
	away = away.normalized() if away.length() > 0.01 else Vector3.RIGHT
	return _crucible.global_position + away * idle_offset


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _set_state(value: State) -> void:
	if value == state:
		return
	state = value
	_state_timer = 0.0
	_rotor_sound.running = value != State.INACTIVE
	state_changed.emit(value)


func _on_exiting() -> void:
	if is_carrying():
		_release(false)
	else:
		_unclaim()


# --- Look -------------------------------------------------------------------------------------

func _update_beam() -> void:
	var on := is_carrying()
	_beam.visible = on
	_beam_light.light_energy = (1.2 + 0.3 * sin(_time * 23.0)) if on else 0.0
	if not on:
		return
	var from := _emitter.global_position
	var to := _piece_top(_target)
	var length := maxf(from.distance_to(to), 0.02)
	var middle := (from + to) * 0.5
	var up := (from - to) / length
	var side := up.cross(Vector3.FORWARD) if absf(up.dot(Vector3.FORWARD)) < 0.9 else up.cross(Vector3.RIGHT)
	var basis := Basis(side.normalized(), up, side.normalized().cross(up)).orthonormalized()
	_beam.global_transform = Transform3D(basis.scaled(Vector3(1.0, length, 1.0)), middle)
	_beam_light.global_position = to + Vector3(0.0, 0.05, 0.0)


func _animate(delta: float) -> void:
	var flat_speed := Vector2(velocity.x, velocity.z).length()
	if flat_speed > 0.4:
		_yaw = lerp_angle(_yaw, atan2(velocity.x, velocity.z), 1.0 - exp(-delta * 3.0))
	_apply_visual(delta)
	var thrust := clampf(1.0 + _smoothed_accel.y * 0.15 + flat_speed * 0.08, 0.6, 1.8)
	for i in _rotors.size():
		_rotors[i].rotate_y((rotor_speed * thrust if i % 2 == 0 else -rotor_speed * thrust) * delta)


func _apply_visual(delta: float) -> void:
	# Tilt into the acceleration (nose down speeding up, as a quadcopter does).
	var forward := Vector3(sin(_yaw), 0.0, cos(_yaw))
	var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
	var max_tilt := deg_to_rad(tilt_degrees)
	var want := Vector2(clampf(_smoothed_accel.dot(forward) * 0.08 + velocity.dot(forward) * 0.05, -max_tilt, max_tilt),
			clampf(-_smoothed_accel.dot(right) * 0.08 - velocity.dot(right) * 0.05, -max_tilt, max_tilt))
	_tilt = _tilt.lerp(want, 1.0 - exp(-delta * 6.0)) if delta > 0.0 else Vector2.ZERO
	var basis := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _tilt.x) * Basis(Vector3.FORWARD, _tilt.y)
	var bob := sin(_time * 2.3) * 0.02 if state != State.INACTIVE and state != State.LIFTING_OFF else 0.0
	_visual.transform = Transform3D(basis, Vector3(0.0, bob, 0.0))


func _make_visuals() -> void:
	for rotor in _rotors:
		rotor.queue_free()
	_rotors.clear()
	var grid := blueprint.get_grid()
	var palette := blueprint.get_palette()
	var parts := blueprint.source.get_part_map()
	var blade_color := Color.GRAY
	var size := blueprint.voxel_size
	var extent := blueprint.get_extent()
	var offset := Vector3(extent.x * 0.5, 0.0, extent.z * 0.5)
	var body_cells: Array[Vector3] = []
	var body_colors: Array[Color] = []
	# Blades by quadrant: centre (x, z) halves of the model.
	var blades: Array[Array] = [[], [], [], []]
	for idx in grid.cells.size():
		var cell := grid.cells[idx]
		if cell == VoxelGrid.EMPTY:
			continue
		var p := Vector3(grid.position_of(idx))
		var center := (p + Vector3.ONE * 0.5) * size - offset
		if parts.get(cell) == BLADE_PART:
			blade_color = palette[cell]
			var q := (1 if center.x > 0.0 else 0) + (2 if center.z > 0.0 else 0)
			blades[q].append(center)
		else:
			body_cells.append(center)
			body_colors.append(palette[cell] if cell < palette.size() else Color.GRAY)
	_body_voxels.multimesh = _multimesh(body_cells, body_colors, Vector3.ZERO, size)
	for q in 4:
		if blades[q].is_empty():
			continue
		var pivot := Vector3.ZERO
		for c: Vector3 in blades[q]:
			pivot += c
		pivot /= blades[q].size()
		var rotor := Node3D.new()
		rotor.name = "Rotor%d" % q
		rotor.position = pivot
		var mesh := MultiMeshInstance3D.new()
		var colors: Array[Color] = []
		colors.resize(blades[q].size())
		colors.fill(blade_color)
		var cells: Array[Vector3] = []
		cells.assign(blades[q])
		mesh.multimesh = _multimesh(cells, colors, pivot, size)
		mesh.material_override = _body_voxels.material_override
		rotor.add_child(mesh)
		_visual.add_child(rotor)
		_rotors.append(rotor)


func _multimesh(cells: Array[Vector3], colors: Array[Color], origin: Vector3, size: float) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	var box := BoxMesh.new()
	box.size = Vector3.ONE * size
	mm.mesh = box
	mm.instance_count = cells.size()
	for i in cells.size():
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, cells[i] - origin))
		mm.set_instance_color(i, colors[i])
		mm.set_instance_custom_data(i, Color(-1000.0, 0.0, 0.0, 0.0))
	return mm
