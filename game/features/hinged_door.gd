class_name HingedDoor
extends Node3D
## The hinge between a cabinet (the parent VoxelBody) and its door (another VoxelBody), made by
## HingedDoorFeature. The hinge turns around this node's Z axis; positive angles open the door.
## Closed doors are latched so they don't flap around; interacting opens or closes them with
## the hinge motor.
##
## The joint itself is not made of voxels, so the voxels along the hinge line stand in for it:
## the hinge holds while the door and the cabinet each keep enough of theirs. Cut along the hinge
## (on either side) and it breaks; the door comes off. If the part of the cabinet holding the
## hinge is cut loose as a piece (a gate post sawn off), the hinge moves to that piece, and the
## door goes with it.
##
## On a loose cabinet (a fridge, a locker in the junk) a closed door is simply part of the
## cabinet's body: no joint, nothing to jitter. It becomes its own body on the hinge when it is
## opened (wake), and goes back into the cabinet once it is shut again and everything is still.
## Cut along a closed door's seam and it comes off as a piece, like any other cut.

signal broken
## Someone set it moving, open or shut.
signal swung(opening: bool)
## It fell shut.
signal latched
## The door became its own body (it was merged into the cabinet and is opening).
signal woke(door: VoxelBody)

## Speed of the motor (rad/s) and how hard it pushes.
const MOTOR_SPEED := 3.0
const MOTOR_IMPULSE := 4.0
## Within this angle (rad) of closed, a closing door latches.
const LATCH_ANGLE := 0.05
## A driven door that turns less than STALL_ANGLE (rad) in STALL_TIME (s) is blocked (someone
## stands in the way): the motor lets go, like a powered gate's safety stop, and the door
## swings free so it can be pushed aside.
const STALL_ANGLE := 0.02
const STALL_TIME := 0.3
## Voxels whose centre is within this many voxels of the hinge line hold the hinge.
const HINGE_REACH := 2.0
## The hinge breaks when either side keeps less than this share of its hinge voxels.
const MIN_HINGE_SHARE := 0.25
## A locked door unlocks when its lock part keeps less than this share of its voxels.
const LOCK_BREAK_SHARE := 0.5
## A shut door goes back into its cabinet after both have been this still (m/s, rad/s) for
## MERGE_AFTER seconds, if the joint holds it within MERGE_ERROR of where it belongs (m).
const MERGE_SPEED := 0.05
const MERGE_SPIN := 0.1
const MERGE_AFTER := 0.5
const MERGE_ERROR := 0.004
## A merged door counts as gone when its cabinet keeps less than this share of its voxels (it
## came off with a piece that was cut away).
const MERGED_LOSS_SHARE := 0.5

## The door's body while it is its own body on the hinge; null while merged into the cabinet.
var door: VoxelBody
## The part whose voxels form the door, to split it off the cabinet when it opens.
var door_part: VoxelPart
## Whether a shut, still door goes back into a loose cabinet (see the class description).
var merges := true
var open_angle := deg_to_rad(105.0)
var locked := false
## On the cabinet: cut it mostly away and a locked door unlocks (see HingedDoorFeature).
var lock_part: VoxelPart
## Impulse per physics step the hinge resists turning with when not driven (see
## HingedDoorFeature.hinge_friction). 0: swings freely.
var friction := 0.0

var _joint: HingeJoint3D
var _interactable: Interactable
## Door relative to the cabinet when closed.
var _closed_relative: Transform3D
## +1 opening, -1 closing, 0 idle.
var _moving := 0
## Grid indices of the voxels along the hinge line, on the door and on the cabinet, and how many
## each side needs to keep.
var _door_hinge := PackedInt32Array()
var _cabinet_hinge := PackedInt32Array()
var _door_needs := 1
var _cabinet_needs := 1
## The joint measures angles from the pose it was configured in; after moving to another
## cabinet body that pose may be open, so limits are shifted by the angle at that moment.
var _limit_offset := 0.0
## Stall check while driving: angle at the last check and time since.
var _stall_angle := 0.0
var _stall_time := 0.0
## While merged: the door's voxels are part of the cabinet. And how many it had then.
var _merged := false
var _merged_count := 0
## How long a shut door has been still enough to merge.
var _still_time := 0.0
## From save_state(), used up by _ready(): the door goes back on the hinge as it hung.
var _restored := {}


func _ready() -> void:
	var cabinet := get_parent() as VoxelBody
	_interactable = Interactable.new()
	_interactable.name = "Handle"
	_interactable.interacted.connect(func(_by: Node) -> void: toggle())
	add_child(_interactable)
	_watch_cabinet(cabinet)
	if door == null:
		_enter_merged(cabinet)
	elif not _restored.is_empty():
		_hang_restored(cabinet)
	else:
		_hang(cabinet)
	if _merged and _restored.has("merged_count"):
		_merged_count = _restored.merged_count
	_restored = {}
	_update_prompt()


## What HingedDoorFeature saves: where the hinge is on its body, how the door hangs on it, and
## how much of the hinge there was to begin with (so saving doesn't mend a half-cut one).
func save_state(context: SaveContext) -> Dictionary:
	var state := {"at": SaveContext.pack_transform(transform), "locked": locked, "merged": _merged}
	if _merged:
		state.merged_count = _merged_count
	else:
		state.door = context.id_of(door)
		state.closed = SaveContext.pack_transform(_closed_relative)
		state.angle = get_angle()
		state.needs = Vector2i(_door_needs, _cabinet_needs)
	return state


## Before adding it to the tree: be as save_state() described. `door` is set already, and
## stands where it was saved.
func restore(state: Dictionary) -> void:
	_restored = state
	transform = SaveContext.unpack_transform(state.at)
	locked = state.locked


## Hangs a door that may stand open: the joint takes the pose it is made in as closed, so shut
## the door for that, then put it back.
func _hang_restored(cabinet: VoxelBody) -> void:
	var angle: float = _restored.angle
	var closed: Transform3D = SaveContext.unpack_transform(_restored.closed)
	door.global_transform = cabinet.global_transform * closed
	_hang(cabinet)
	_door_needs = _restored.needs.x
	_cabinet_needs = _restored.needs.y
	if angle > LATCH_ANGLE:
		door.global_transform = cabinet.global_transform * transform \
				* Transform3D(Basis(Vector3.BACK, angle), Vector3.ZERO) * transform.affine_inverse() * closed
		_joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, open_angle)
		_stop()


## True while the door is part of the cabinet's body (shut, nothing moving it).
func is_merged() -> bool:
	return _merged


## Where the handle is (world), merged or not.
func get_handle_position() -> Vector3:
	return _interactable.global_position


## Makes the door its own body on the hinge now, if it is merged. Returns false if there is no
## door left to split off. Opening does this by itself.
func wake() -> bool:
	if not _merged:
		return door != null
	var cabinet := get_parent() as VoxelBody
	var slot := _door_slot(cabinet)
	var cells := PackedInt32Array()
	if slot > 0:
		var parts := cabinet.grid.parts
		var solid := cabinet.grid.cells
		for i in parts.size():
			if parts[i] == slot and solid[i] != VoxelGrid.EMPTY:
				cells.append(i)
	var split := cabinet.split_off(cells) if not cells.is_empty() else null
	if split == null:
		_lose_door()
		return false
	door = split
	_merged = false
	if not cabinet.lit_changed.is_connected(_on_cabinet_lit):
		cabinet.lit_changed.connect(_on_cabinet_lit)
	_hang(cabinet)
	woke.emit(door)
	# A hinge already cut through while the door was merged gives way at once.
	_check_hinge()
	return is_attached()


## Lights painted on the door go with the machine's, while it hangs on it.
func _on_cabinet_lit(lit: bool) -> void:
	if door != null and is_instance_valid(door) and is_attached():
		door.set_lit(lit)


func _enter_merged(cabinet: VoxelBody) -> void:
	_merged = true
	door = null
	_still_time = 0.0
	var slot := _door_slot(cabinet)
	_merged_count = cabinet.get_part_count(slot) if slot > 0 else 0
	var bounds := cabinet.get_part_bounds()
	if bounds.has(slot):
		_interactable.global_position = cabinet.global_transform * bounds[slot].get_center()
	if _interactable.get_parent() != self:
		_interactable.reparent(self)
	set_physics_process(false)


## Joins the door body to the cabinet with the hinge joint, latched shut.
func _hang(cabinet: VoxelBody) -> void:
	_closed_relative = cabinet.global_transform.affine_inverse() * door.global_transform
	_limit_offset = 0.0
	_joint = HingeJoint3D.new()
	_joint.name = "Joint"
	# The joint turns body B around its -Z for positive angles; flip it so positive angles turn
	# the door around this node's +Z, the open direction.
	_joint.transform = Transform3D(Basis(Vector3.RIGHT, PI), Vector3.ZERO)
	add_child(_joint)
	_joint.node_a = _joint.get_path_to(cabinet)
	_joint.node_b = _joint.get_path_to(door)
	_joint.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	_joint.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE, MOTOR_IMPULSE)
	_latch()
	_interactable.reparent(door)
	_interactable.global_position = door.global_transform * (door.get_extent() * 0.5)
	_door_hinge = _cells_along_hinge(door)
	_cabinet_hinge = _cells_along_hinge(cabinet)
	_door_needs = maxi(1, ceili(_door_hinge.size() * MIN_HINGE_SHARE))
	_cabinet_needs = maxi(1, ceili(_cabinet_hinge.size() * MIN_HINGE_SHARE))
	door.voxels_removed.connect(_on_voxels_removed)
	door.piece_detached.connect(_on_piece_detached)
	_still_time = 0.0
	set_physics_process(true)


## Puts a shut, still door back into its cabinet: it stops being a body of its own.
func _merge() -> bool:
	var cabinet := get_parent() as VoxelBody
	if not _closed_relative.basis.is_equal_approx(Basis.IDENTITY):
		return false
	var offset := Vector3i((_closed_relative.origin / cabinet.voxel_size).round())
	if not cabinet.absorb(door, offset):
		return false
	door.voxels_removed.disconnect(_on_voxels_removed)
	door.piece_detached.disconnect(_on_piece_detached)
	_interactable.reparent(self)
	_joint.queue_free()
	_joint = null
	door.queue_free()
	_enter_merged(cabinet)
	return true


func _door_slot(cabinet: VoxelBody) -> int:
	return cabinet.tags.parts.find(door_part) if cabinet.tags != null and door_part != null else -1


## Whether everything is still enough for a shut door to go back into its cabinet.
func _can_merge() -> bool:
	var cabinet := get_parent() as VoxelBody
	if not merges or cabinet.freeze or cabinet.anchored or door_part == null or _moving != 0:
		return false
	if door.hand_driven or door.heat.is_hot() or cabinet.is_fracturing() or door.is_fracturing():
		return false
	if get_angle() > LATCH_ANGLE or get_hinge_error() > MERGE_ERROR:
		return false
	for body: VoxelBody in [cabinet, door]:
		if body.linear_velocity.length() > MERGE_SPEED or body.angular_velocity.length() > MERGE_SPIN:
			return false
	return true


## The merged door went with a piece cut off the cabinet: there is no door to open any more.
func _lose_door() -> void:
	if is_instance_valid(_interactable):
		_interactable.queue_free()
	_merged = false
	broken.emit()
	queue_free()


func _physics_process(delta: float) -> void:
	if _merged:
		return
	if not is_instance_valid(door) or not door.is_inside_tree():
		queue_free()
		return
	if not is_attached():
		return
	if _can_merge():
		_still_time += delta
		if _still_time >= MERGE_AFTER and _merge():
			return
	else:
		_still_time = 0.0
	var angle := get_angle()
	if _moving > 0 and angle >= open_angle - 0.05:
		_stop()
	elif _moving < 0 and angle <= LATCH_ANGLE:
		_latch()
		latched.emit()
	elif _moving != 0:
		_stall_time += delta
		if absf(angle - _stall_angle) >= STALL_ANGLE:
			_stall_angle = angle
			_stall_time = 0.0
		elif _stall_time >= STALL_TIME:
			_stop()


## How far (m) the door is from where the hinge should hold it at its current angle. Joints
## give a little under load; after a hard knock this can stay at a few centimetres.
func get_hinge_error() -> float:
	if _merged:
		return 0.0
	var cabinet := get_parent() as Node3D
	var ideal := cabinet.global_transform * transform * Transform3D(Basis(Vector3.BACK, get_angle()), Vector3.ZERO) \
			* transform.affine_inverse() * _closed_relative
	return ideal.origin.distance_to(door.global_position)


## Whether the hinge still holds the door.
func is_attached() -> bool:
	return (_merged or _joint != null) and not is_queued_for_deletion()


func is_open() -> bool:
	return not _merged and (get_angle() > LATCH_ANGLE * 2.0 or _moving > 0)


## How far the door is open (rad), 0 when closed.
func get_angle() -> float:
	if _merged:
		return 0.0
	var cabinet := get_parent() as Node3D
	var relative := cabinet.global_transform.affine_inverse() * door.global_transform
	var turn := (relative.basis * _closed_relative.basis.inverse()).get_rotation_quaternion()
	var axis := transform.basis.z.normalized()
	return 2.0 * atan2(Vector3(turn.x, turn.y, turn.z).dot(axis), turn.w)


func toggle() -> void:
	if locked:
		return
	if is_open():
		close()
	else:
		open()


func open() -> void:
	if locked or not is_attached():
		return
	if _merged and not wake():
		return
	_joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -_limit_offset)
	_joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, open_angle - _limit_offset)
	_drive(1)
	swung.emit(true)


func close() -> void:
	_drive(-1)
	swung.emit(false)


func _drive(direction: int) -> void:
	if not is_attached() or _merged:
		return
	_moving = direction
	_stall_angle = get_angle()
	_stall_time = 0.0
	_joint.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, true)
	_joint.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE, MOTOR_IMPULSE)
	_joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, MOTOR_SPEED * direction)
	door.sleeping = false
	(get_parent() as VoxelBody).sleeping = false
	_update_prompt()


## Leaves an open door swinging within its limits: freely, or held by the hinge's friction.
func _stop() -> void:
	_moving = 0
	if not is_attached() or _merged:
		return
	if friction > 0.0:
		# A motor that wants no motion and gives up past `friction`: friction in the hinge.
		_joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, 0.0)
		_joint.set_param(HingeJoint3D.PARAM_MOTOR_MAX_IMPULSE, friction)
	else:
		_joint.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, false)
	_update_prompt()


func _latch() -> void:
	_moving = 0
	if not is_attached() or _merged:
		return
	_joint.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, false)
	_joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -_limit_offset)
	_joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, -_limit_offset)
	_update_prompt()


func _update_prompt() -> void:
	if _interactable == null:
		return
	if locked:
		_interactable.prompt = "Locked - cut the lock" if lock_part != null else "Locked - cut it open"
	else:
		_interactable.prompt = "Close" if is_open() else "Open"


## Unlocks once the lock part on the cabinet is mostly gone.
func _check_lock(cabinet: VoxelBody) -> void:
	if not locked or not is_instance_valid(cabinet) or cabinet.tags == null:
		return
	var slot := cabinet.tags.parts.find(lock_part)
	if slot > 0 and cabinet.get_part_integrity(slot) < LOCK_BREAK_SHARE:
		locked = false
		_update_prompt()


## Takes the door off: the joint goes, the door falls free and can no longer be opened.
func detach() -> void:
	if not is_attached():
		return
	if _merged:
		_lose_door()
		return
	_joint.queue_free()
	_joint = null
	if is_instance_valid(_interactable):
		_interactable.queue_free()
	for body: VoxelBody in [door, get_parent() as VoxelBody]:
		if is_instance_valid(body):
			body.sleeping = false
			if body.voxels_removed.is_connected(_on_voxels_removed):
				body.voxels_removed.disconnect(_on_voxels_removed)
			if body.voxels_removed.is_connected(_on_cabinet_removed):
				body.voxels_removed.disconnect(_on_cabinet_removed)
			if body.piece_detached.is_connected(_on_piece_detached):
				body.piece_detached.disconnect(_on_piece_detached)
			if body.piece_detached.is_connected(_on_cabinet_piece_detached):
				body.piece_detached.disconnect(_on_cabinet_piece_detached)
	broken.emit()
	queue_free()


func _on_voxels_removed(_cells: PackedInt32Array) -> void:
	_check_hinge()


func _watch_cabinet(cabinet: VoxelBody) -> void:
	cabinet.voxels_removed.connect(_on_cabinet_removed)
	cabinet.piece_detached.connect(_on_cabinet_piece_detached)


func _on_cabinet_removed(_cells: PackedInt32Array) -> void:
	_check_lock(get_parent() as VoxelBody)
	if not _merged:
		_check_hinge()


## A piece came off the cabinet: if it took the hinge with it, the hinge (and the door) go with
## the piece; otherwise check what is left. A merged door that went with the piece is gone.
func _on_cabinet_piece_detached(piece: VoxelBody) -> void:
	if _merged:
		var slot := _door_slot(get_parent() as VoxelBody)
		if slot > 0 and (get_parent() as VoxelBody).get_part_count(slot) < _merged_count * MERGED_LOSS_SHARE:
			_lose_door()
		return
	if not is_attached() or not is_instance_valid(door):
		return
	var cabinet := get_parent() as VoxelBody
	if _count_solid(cabinet, _cabinet_hinge) >= _cabinet_needs:
		_check_hinge()
		return
	var moved := _map_cells(cabinet, piece, _cabinet_hinge)
	if moved.size() < _cabinet_needs:
		_check_hinge()
		return
	_move_to(cabinet, piece, moved)


## Re-hangs the door on `piece`, which just came off `cabinet` with the hinge voxels `cells`.
func _move_to(cabinet: VoxelBody, piece: VoxelBody, cells: PackedInt32Array) -> void:
	var angle := get_angle()
	var cabinet_to_piece := piece.global_transform.affine_inverse() * cabinet.global_transform
	_closed_relative = cabinet_to_piece * _closed_relative
	# The new joint is built from where the door is now; any stretch of the old joint at this
	# moment would be kept for good. Put the door exactly where the hinge says it is.
	var hinge_local := cabinet_to_piece * transform
	door.global_transform = piece.global_transform * hinge_local * Transform3D(Basis(Vector3.BACK, angle), Vector3.ZERO) \
			* hinge_local.affine_inverse() * _closed_relative
	cabinet.voxels_removed.disconnect(_on_cabinet_removed)
	cabinet.piece_detached.disconnect(_on_cabinet_piece_detached)
	reparent(piece)
	_cabinet_hinge = cells
	_watch_cabinet(piece)
	# The joint takes the current pose as its zero; keep limits where they were.
	_limit_offset = angle
	_joint.node_a = _joint.get_path_to(piece)
	if _moving > 0:
		open()
	elif _moving < 0:
		_drive(-1)
	elif angle <= LATCH_ANGLE:
		_latch()
	else:
		_joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -_limit_offset)
		_joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, open_angle - _limit_offset)
	piece.sleeping = false
	door.sleeping = false


## Grid indices in `to` (a piece cut from `from`) of the given solid cells of `from` that went
## with it.
static func _map_cells(from: VoxelBody, to: VoxelBody, cells: PackedInt32Array) -> PackedInt32Array:
	var offset := Vector3i((from.to_local(to.global_position) / from.voxel_size).round())
	var out := PackedInt32Array()
	for idx in cells:
		var p := from.grid.position_of(idx) - offset
		if to.grid.is_inside(p) and to.grid.get_cell(p) != VoxelGrid.EMPTY:
			out.append(to.grid.index_of(p))
	return out


func _on_piece_detached(_piece: VoxelBody) -> void:
	# The detaching cells are already gone from the body they left; if the hinge voxels went
	# with them, the rest of the door (or cabinet) is no longer held.
	_check_hinge()


func _check_hinge() -> void:
	if not is_attached() or not is_instance_valid(door):
		return
	if _count_solid(door, _door_hinge) < _door_needs \
			or _count_solid(get_parent() as VoxelBody, _cabinet_hinge) < _cabinet_needs:
		detach()


static func _count_solid(body: VoxelBody, cells: PackedInt32Array) -> int:
	var solid := body.grid.cells
	var count := 0
	for idx in cells:
		if solid[idx] != VoxelGrid.EMPTY:
			count += 1
	return count


## The body's voxels whose centres lie within HINGE_REACH voxels of the hinge line.
func _cells_along_hinge(body: VoxelBody) -> PackedInt32Array:
	var to_local := body.global_transform.affine_inverse()
	var point := to_local * global_position
	var axis := (to_local.basis * global_basis.z).normalized()
	var reach := HINGE_REACH * body.voxel_size
	var cells := body.grid.cells
	var out := PackedInt32Array()
	for idx in cells.size():
		if cells[idx] == VoxelGrid.EMPTY:
			continue
		var offset := (Vector3(body.grid.position_of(idx)) + Vector3.ONE * 0.5) * body.voxel_size - point
		if (offset - axis * offset.dot(axis)).length() < reach:
			out.append(idx)
	return out
