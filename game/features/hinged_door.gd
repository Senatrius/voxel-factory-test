class_name HingedDoor
extends Node3D
## The hinge between a cabinet (the parent VoxelBody) and its door (another VoxelBody), made by
## HingedDoorFeature. The hinge turns around this node's Z axis; positive angles open the door.
## Closed doors are latched so they don't flap around; interacting opens or closes them with
## the hinge motor.

## Speed of the motor (rad/s) and how hard it pushes.
const MOTOR_SPEED := 3.0
const MOTOR_IMPULSE := 4.0
## Within this angle (rad) of closed, a closing door latches.
const LATCH_ANGLE := 0.05

var door: VoxelBody
var open_angle := deg_to_rad(105.0)
var locked := false

var _joint: HingeJoint3D
var _interactable: Interactable
## Door relative to the cabinet when closed.
var _closed_relative: Transform3D
## +1 opening, -1 closing, 0 idle.
var _moving := 0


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


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(door) or not door.is_inside_tree():
		queue_free()
		return
	if _moving > 0 and get_angle() >= open_angle - 0.05:
		_stop()
	elif _moving < 0 and get_angle() <= LATCH_ANGLE:
		_latch()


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
	if locked:
		return
	_joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, 0.0)
	_joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, open_angle)
	_drive(1)


func close() -> void:
	_drive(-1)


func _drive(direction: int) -> void:
	_moving = direction
	_joint.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, true)
	_joint.set_param(HingeJoint3D.PARAM_MOTOR_TARGET_VELOCITY, MOTOR_SPEED * direction)
	door.sleeping = false
	(get_parent() as VoxelBody).sleeping = false
	_update_prompt()


## Leaves an open door swinging freely within its limits.
func _stop() -> void:
	_moving = 0
	_joint.set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, false)
	_update_prompt()


func _latch() -> void:
	_moving = 0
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
