class_name GrabTool
extends Node3D
## Grabs a loose VoxelBody at the point under the crosshair while the grab action (right mouse)
## is held, and pulls that point towards the same spot in front of the camera with a spring.
## Release to let go; let go while swinging to throw. The mouse wheel moves the spot closer or
## further away.
##
## Strength is a force limit, not a yes or no: things up to lift_mass lift off the ground,
## heavier ones can only be dragged along it (the sideways pull is drag_ratio times stronger
## than the lift), and too heavy ones don't budge. The Carry strength upgrade multiplies
## lift_mass. Because the pull acts on the grabbed point, things swing and hang from where they
## are held.
##
## Works alongside the torch: hold a part while cutting it free. When a piece breaks off the held
## body and the grabbed voxel is in it, the grab moves to that piece. Fixed (anchored) bodies
## can be grabbed too; they don't move, but whatever is cut loose under your hand comes with you.
##
## Also reports what the player is looking at, for the HUD.

signal grabbed(body: VoxelBody)
signal released(body: VoxelBody)

## Heaviest thing you can lift (kg) before upgrades.
@export var lift_mass := 40.0
## Sideways pull relative to the lift. Things heavier than lift_mass slide along the ground if
## this beats their friction; roughly, up to this many times lift_mass.
@export var drag_ratio := 3.0
## How far away things can be grabbed (meters).
@export var reach := 3.0
## Closest and furthest the held point can be brought with the mouse wheel.
@export var min_hold_distance := 0.6
@export var max_hold_distance := 2.5
@export var wheel_step := 0.15
## Spring frequency (1/s): how quickly the held point follows the view.
@export var stiffness := 12.0
@export var damping_ratio := 1.0
## Spin damping on the held body (1/s), so it swings without spinning wildly.
@export var spin_damping := 4.0
## Fastest a held body may move (m/s), so a flick doesn't fire things through walls.
@export var max_speed := 12.0
## A held body moves at most this share of its own thinnest side per physics step (and its
## corners no faster when it spins). Collision is checked once per step, so anything moving
## further than about half its thickness in one step can pass through thin sheet (a shelf, a
## panel) or end up stuck inside it. Small things are slowed the most.
@export var max_step_share := 0.4
## The grip breaks when the held point is stuck this far behind (not closing in at least
## min_closing_speed) for break_time seconds. A quick look around doesn't break it; something
## too heavy, or caught on something, does.
@export var break_distance := 1.0
@export var break_time := 0.3
@export var min_closing_speed := 0.5
## Walking speed multiplier at full load (dragging the heaviest thing you can move).
@export_range(0.1, 1.0) var full_load_speed := 0.45
@export_flags_3d_physics var collision_mask := PhysicsLayers.WORLD | PhysicsLayers.CABLES
## Body ignored by the grab ray and never collides with held things, usually the player.
@export var ignore: PhysicsBody3D

var held: VoxelBody
## Status line for the HUD.
var hint := ""
## The VoxelBody under the crosshair (null while holding).
var looked_at: VoxelBody
## Hands busy (climbing a ladder): nothing can be grabbed.
var holstered := false

## Grabbed point in the held body's local space, and its distance from the camera.
var _local_point := Vector3.ZERO
## The voxel under the grabbed point, in the held body's grid.
var _cell := Vector3i.ZERO
var _distance := 1.0
var _lag_time := 0.0
## Let-go bodies still overlapping the ignored body (the player). They keep their collision
## exception until clear: dropped inside the capsule, the solver would push the two apart in one
## step and launch the player, or stand them on top of it.
var _clearing: Array[VoxelBody] = []


func is_holding() -> bool:
	return is_instance_valid(held)


## Heaviest mass that can be lifted, after upgrades.
func get_lift_mass() -> float:
	return Upgrades.get_value(UpgradeId.CARRY_STRENGTH, lift_mass)


## Roughly the heaviest mass that can be dragged along the ground.
func get_drag_mass() -> float:
	return get_lift_mass() * drag_ratio


## Fixed bodies can't move, but can be held until a piece comes free.
## Indestructible fixtures can't be held: nothing can come loose from them under your hand.
func can_hold(body: VoxelBody) -> bool:
	return body != null and not body.indestructible


func can_lift(body: VoxelBody) -> bool:
	return body != null and not body.freeze and body.mass <= get_lift_mass()


func can_drag(body: VoxelBody) -> bool:
	return body != null and not body.freeze and body.mass <= get_drag_mass()


## Walking speed multiplier for what is held (1 when empty-handed).
func get_speed_scale() -> float:
	if not is_holding():
		return 1.0
	return lerpf(1.0, full_load_speed, clampf(held.mass / get_drag_mass(), 0.0, 1.0))


func _unhandled_input(event: InputEvent) -> void:
	if holstered:
		return
	if event.is_action_pressed(InputActions.GRAB):
		_try_grab()
	elif event.is_action_released(InputActions.GRAB):
		release()
	elif is_holding() and event.is_action_pressed(InputActions.HOLD_CLOSER):
		_distance = maxf(_distance - wheel_step, min_hold_distance)
	elif is_holding() and event.is_action_pressed(InputActions.HOLD_FURTHER):
		_distance = minf(_distance + wheel_step, max_hold_distance)


func _physics_process(delta: float) -> void:
	_update_clearing()
	if holstered:
		release()
		looked_at = null
		return
	if is_holding() and not Input.is_action_pressed(InputActions.GRAB):
		# Missed the release (menu opened, focus lost).
		release()
	if not is_holding():
		held = null
		var hit := _cast()
		looked_at = hit.get("collider") as VoxelBody
		if looked_at != null:
			# What the player looks at collides exactly (see VoxelBody.collision_detail).
			looked_at.request_detailed_collision()
		return
	looked_at = null
	_pull(delta)


## Lets go of the held body, which keeps its velocity.
func release() -> void:
	if is_instance_valid(held):
		_detach(held)
		released.emit(held)
	held = null
	hint = ""


func _try_grab() -> void:
	var hit := _cast()
	var body := hit.get("collider") as VoxelBody
	# Something resting inside a container rides along frozen; taking it lets it go.
	ContainerContents.release_item(body)
	if not can_hold(body):
		return
	var point: Vector3 = hit.position
	var normal: Vector3 = hit.normal
	_attach(body, point)
	# The hit is on the surface; the grabbed voxel is half a voxel inside it.
	_cell = Vector3i((body.to_local(point - normal * body.voxel_size * 0.5) / body.voxel_size).floor())
	_distance = clampf(global_position.distance_to(point), min_hold_distance, max_hold_distance)
	_lag_time = 0.0
	hint = ""
	grabbed.emit(held)


func _attach(body: VoxelBody, point: Vector3) -> void:
	held = body
	_clearing.erase(body)
	_local_point = body.to_local(point)
	# Held things pass through the player, so they can't push the player around or be stood on.
	if ignore != null:
		body.add_collision_exception_with(ignore)
	body.piece_detached.connect(_on_piece_detached)
	body.hand_driven = true
	body.sleeping = false


func _detach(body: VoxelBody) -> void:
	body.hand_driven = false
	if ignore != null:
		if _overlaps_ignore(body):
			_clearing.append(body)
		else:
			body.remove_collision_exception_with(ignore)
	if body.piece_detached.is_connected(_on_piece_detached):
		body.piece_detached.disconnect(_on_piece_detached)


## Bodies that pass through the player now: the one held and those not yet clear of it.
func get_passing() -> Array[VoxelBody]:
	var out: Array[VoxelBody] = []
	if is_instance_valid(held):
		out.append(held)
	for body in _clearing:
		if is_instance_valid(body):
			out.append(body)
	return out


## Lets `body` pass through the player until it is let go (unfrozen) and the two are apart
## (something taken out of a container slides out towards them).
func pass_through(body: VoxelBody) -> void:
	if ignore == null or body == null or _clearing.has(body) or body == held:
		return
	body.add_collision_exception_with(ignore)
	_clearing.append(body)


## Gives back collision with the player to dropped bodies that are now clear of it.
func _update_clearing() -> void:
	for i in range(_clearing.size() - 1, -1, -1):
		var body := _clearing[i]
		if not is_instance_valid(body):
			_clearing.remove_at(i)
		elif not body.freeze and not _overlaps_ignore(body):
			body.remove_collision_exception_with(ignore)
			_clearing.remove_at(i)


## True when any of the ignored body's shapes touches body (a small margin included, so the
## exception isn't dropped while the two are still skin to skin).
func _overlaps_ignore(body: VoxelBody) -> bool:
	if ignore == null or not ignore.is_inside_tree():
		return false
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = body.collision_layer
	query.margin = 0.02
	for owner_id in ignore.get_shape_owners():
		if ignore.is_shape_owner_disabled(owner_id):
			continue
		var owner_transform := ignore.global_transform * ignore.shape_owner_get_transform(owner_id)
		for i in ignore.shape_owner_get_shape_count(owner_id):
			query.shape = ignore.shape_owner_get_shape(owner_id, i)
			query.transform = owner_transform
			for hit in space.intersect_shape(query, 32):
				if hit.collider == body:
					return true
	return false


## A piece broke off the held body: if the grabbed voxel went with it, hold the piece instead.
func _on_piece_detached(piece: VoxelBody) -> void:
	var offset := Vector3i((held.to_local(piece.global_position) / held.voxel_size).round())
	var cell := _cell - offset
	if not piece.grid.is_inside(cell) or piece.grid.get_cell(cell) == VoxelGrid.EMPTY:
		return
	var point := held.to_global(_local_point)
	_detach(held)
	_attach(piece, point)
	_cell = cell
	_lag_time = 0.0


## Spring from the grabbed point to the spot in front of the camera, with gravity cancelled,
## limited by strength: upwards by the lift, sideways by the drag.
func _pull(delta: float) -> void:
	var gravity := held.get_gravity()
	var point := held.to_global(_local_point)
	var center := held.global_transform * held.center_of_mass
	var point_velocity := held.linear_velocity + held.angular_velocity.cross(point - center)
	var target := global_position - global_basis.z * _distance
	var error := target - point

	var closing := point_velocity.dot(error.normalized())
	if error.length() > break_distance and closing < min_closing_speed:
		_lag_time += delta
		if _lag_time > break_time:
			release()
			hint = "Lost grip"
			return
	else:
		_lag_time = 0.0
	if held.freeze:
		# Nothing to pull; hold on until a piece is cut free.
		hint = "Fixed in place - cut it free"
		return

	var extent := held.get_extent()
	var thinnest := minf(extent.x, minf(extent.y, extent.z))
	var speed_limit := minf(max_speed, thinnest * max_step_share / delta)
	held.linear_velocity = held.linear_velocity.limit_length(speed_limit)
	held.angular_velocity *= exp(-spin_damping * delta)
	# A spinning body's far corners move at radius * spin: hold them to the same limit.
	held.angular_velocity = held.angular_velocity.limit_length(speed_limit / maxf(extent.length() * 0.5, 0.01))

	var omega := stiffness
	var accel := error * omega * omega - point_velocity * 2.0 * damping_ratio * omega
	var force := (accel - gravity) * held.mass
	var lift_force := get_lift_mass() * gravity.length()
	var sideways := Vector3(force.x, 0.0, force.z).limit_length(lift_force * drag_ratio)
	var vertical := clampf(force.y, -lift_force, lift_force)
	var applied := sideways + Vector3.UP * vertical
	# Keep the speed after this step's pull (and gravity) under the limit too, not just before it.
	var predicted := held.linear_velocity + (applied / held.mass + gravity) * delta
	if predicted.length() > speed_limit:
		applied = ((predicted.limit_length(speed_limit) - held.linear_velocity) / delta - gravity) * held.mass
	held.apply_force(applied, point - held.global_position)

	if held.mass > get_drag_mass():
		hint = "Too heavy to move - cut it smaller"
	elif held.mass > get_lift_mass():
		hint = "Too heavy to lift - dragging"
	else:
		hint = ""


func _cast() -> Dictionary:
	var from := global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - global_basis.z * reach, collision_mask)
	if ignore != null:
		query.exclude = [ignore.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)
