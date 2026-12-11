class_name HingedDoor
extends Node3D
## The hinge between a cabinet (the parent VoxelBody) and its door (another VoxelBody), made by
## HingedDoorFeature. The hinge turns around this node's Z axis; positive angles open the door.
## Closed doors are latched so they don't flap around; interacting opens or closes them with
## the hinge motor.
##
## The joint itself is not made of voxels, so the voxels along the hinge line stand in for it:
## the hinge holds while the door and the cabinet each keep enough of theirs. Cut along the hinge
## (on either side) and it breaks; the door comes off.

signal broken

## Speed of the motor (rad/s) and how hard it pushes.
const MOTOR_SPEED := 3.0
const MOTOR_IMPULSE := 4.0
## Within this angle (rad) of closed, a closing door latches.
const LATCH_ANGLE := 0.05
## Voxels whose centre is within this many voxels of the hinge line hold the hinge.
const HINGE_REACH := 2.0
## The hinge breaks when either side keeps less than this share of its hinge voxels.
const MIN_HINGE_SHARE := 0.25

var door: VoxelBody
var open_angle := deg_to_rad(105.0)
var locked := false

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


func _ready() -> void:
	var cabinet := get_parent() as VoxelBody
	_closed_relative = cabinet.global_transform.affine_inverse() * door.global_transform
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
	_interactable = Interactable.new()
	_interactable.name = "Handle"
	_interactable.interacted.connect(func(_by: Node) -> void: toggle())
	door.add_child(_interactable)
	_interactable.global_position = door.global_transform * (door.get_extent() * 0.5)
	_update_prompt()
	_door_hinge = _cells_along_hinge(door)
	_cabinet_hinge = _cells_along_hinge(cabinet)
	_door_needs = maxi(1, ceili(_door_hinge.size() * MIN_HINGE_SHARE))
	_cabinet_needs = maxi(1, ceili(_cabinet_hinge.size() * MIN_HINGE_SHARE))
	for body: VoxelBody in [door, cabinet]:
		body.voxels_removed.connect(_on_voxels_removed)
		body.piece_detached.connect(_on_piece_detached)


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(door) or not door.is_inside_tree():
		queue_free()
		return
	if not is_attached():
		return
	if _moving > 0 and get_angle() >= open_angle - 0.05:
		_stop()
	elif _moving < 0 and get_angle() <= LATCH_ANGLE:
		_latch()


## Whether the hinge still holds the door.
func is_attached() -> bool:
	return _joint != null and not is_queued_for_deletion()


func is_open() -> bool:
	return get_angle() > LATCH_ANGLE * 2.0 or _moving > 0


## How far the door is open (rad), 0 when closed.
func get_angle() -> float:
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
	_joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, 0.0)
	_joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, open_angle)
	_drive(1)


func close() -> void:
	_drive(-1)


func _drive(direction: int) -> void:
	if not is_attached():
		return
	_moving = direction
	_joint.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, true)
	_joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, MOTOR_SPEED * direction)
	door.sleeping = false
	(get_parent() as VoxelBody).sleeping = false
	_update_prompt()


## Leaves an open door swinging freely within its limits.
func _stop() -> void:
	_moving = 0
	if not is_attached():
		return
	_joint.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, false)
	_update_prompt()


func _latch() -> void:
	_moving = 0
	if not is_attached():
		return
	_joint.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, false)
	_joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, 0.0)
	_joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, 0.0)
	_update_prompt()


func _update_prompt() -> void:
	if _interactable == null:
		return
	if locked:
		_interactable.prompt = "Locked - cut it open"
	else:
		_interactable.prompt = "Close" if is_open() else "Open"


## Takes the door off: the joint goes, the door falls free and can no longer be opened.
func detach() -> void:
	if not is_attached():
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
				body.piece_detached.disconnect(_on_piece_detached)
	broken.emit()
	queue_free()


func _on_voxels_removed(_cells: PackedInt32Array) -> void:
	_check_hinge()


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
