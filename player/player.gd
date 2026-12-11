class_name Player
extends CharacterBody3D
## First-person player: walking, running, jumping, mouse look and head bob. The tools under the
## camera (TorchTool, GrabTool) do the work; other systems find the player through GROUP.
## Dragging something heavy slows the player down (GrabTool.get_speed_scale).

enum State { IDLE, WALKING, RUNNING, AIR }

const GROUP := &"player"

const WALK_SPEED := 3.0
const RUN_SPEED := 5.0
const JUMP_VELOCITY := 5.5
const RISE_GRAVITY_SCALE := 2.0
const FALL_GRAVITY_SCALE := 3.0
const MOUSE_SENSITIVITY := 0.2
const PITCH_LIMIT_DEGREES := 85.0
const FOV := 78.75
const SMOOTHING := 10.0
const WALK_HEAD_HEIGHT := 1.8
const RUN_HEAD_HEIGHT := 1.75
const HEAD_BOB_WALK_SPEED := 14.0
const HEAD_BOB_RUN_SPEED := 22.0
const HEAD_BOB_WALK_INTENSITY := 0.05
const HEAD_BOB_RUN_INTENSITY := 0.15

var state := State.IDLE

var _input_direction := Vector2.ZERO
var _direction := Vector3.ZERO
var _head_bob_index := 0.0
var _head_bob_intensity := 0.0

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Eyes/Camera3D
@onready var torch: TorchTool = $Head/Eyes/Camera3D/TorchTool
@onready var grab: GrabTool = $Head/Eyes/Camera3D/GrabTool
@onready var interact: InteractTool = $Head/Eyes/Camera3D/InteractTool
@onready var _eyes: Node3D = $Head/Eyes


func _ready() -> void:
	add_to_group(GROUP)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	camera.fov = FOV


# Unhandled input, so menus see events first.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	var motion := event as InputEventMouseMotion
	if motion != null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(deg_to_rad(-motion.relative.x * MOUSE_SENSITIVITY))
		head.rotate_x(deg_to_rad(-motion.relative.y * MOUSE_SENSITIVITY))
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-PITCH_LIMIT_DEGREES), deg_to_rad(PITCH_LIMIT_DEGREES))


func _physics_process(delta: float) -> void:
	var weight := 1.0 - exp(-SMOOTHING * delta)

	_input_direction = Input.get_vector(InputActions.MOVE_LEFT, InputActions.MOVE_RIGHT,
			InputActions.MOVE_FORWARD, InputActions.MOVE_BACK)
	_update_state()
	_update_camera(delta, weight)

	if not is_on_floor():
		velocity += get_gravity() * delta * (FALL_GRAVITY_SCALE if velocity.y < 0.0 else RISE_GRAVITY_SCALE)
	elif Input.is_action_just_pressed(InputActions.JUMP):
		velocity.y = JUMP_VELOCITY

	var speed := (RUN_SPEED if state == State.RUNNING else WALK_SPEED) * grab.get_speed_scale()

	var wish := (transform.basis * Vector3(_input_direction.x, 0.0, _input_direction.y)).normalized()
	_direction = _direction.lerp(wish, weight)
	velocity.x = _direction.x * speed
	velocity.z = _direction.z * speed

	move_and_slide()


func _update_state() -> void:
	if not is_on_floor():
		state = State.AIR
	elif _input_direction == Vector2.ZERO:
		state = State.IDLE
	elif Input.is_action_pressed(InputActions.RUN):
		state = State.RUNNING
	else:
		state = State.WALKING


func _update_camera(delta: float, weight: float) -> void:
	if state != State.AIR:
		var running := state == State.RUNNING
		head.position.y = lerpf(head.position.y, RUN_HEAD_HEIGHT if running else WALK_HEAD_HEIGHT, weight)
		_head_bob_intensity = HEAD_BOB_RUN_INTENSITY if running else HEAD_BOB_WALK_INTENSITY
		_head_bob_index += (HEAD_BOB_RUN_SPEED if running else HEAD_BOB_WALK_SPEED) * delta

	var bob := Vector2.ZERO
	if _input_direction != Vector2.ZERO:
		bob = Vector2(sin(_head_bob_index * 0.5), sin(_head_bob_index) * 0.5) * _head_bob_intensity

	_eyes.position.x = lerpf(_eyes.position.x, bob.x, weight)
	_eyes.position.y = lerpf(_eyes.position.y, bob.y, weight)
