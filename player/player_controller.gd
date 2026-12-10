extends CharacterBody3D

enum PlayerState {IDLE, WALKING, RUNNING, AIR}

const WALK_SPEED := 3.0
const RUN_SPEED := 5.0
const CARRY_SPEED_SCALE := 0.7
const JUMP_VELOCITY := 5.5
const RISE_GRAVITY_SCALE := 2.0
const FALL_GRAVITY_SCALE := 3.0
const CAM_SENSITIVITY := 0.2
const FOV := 78.75
const LERP_SPEED := 10.0
const WALK_HEAD_HEIGHT := 1.8
const RUN_HEAD_HEIGHT := 1.75
const HEAD_BOB_WALK_SPEED := 14.0
const HEAD_BOB_RUN_SPEED := 22.0
const HEAD_BOB_WALK_INTENSITY := 0.05
const HEAD_BOB_RUN_INTENSITY := 0.15

@onready var head: Node3D = $Head
@onready var eyes: Node3D = $Head/Eyes
@onready var camera: Camera3D = $Head/Eyes/Camera3D
@onready var grab_tool: GrabTool = $Head/Eyes/Camera3D/GrabTool

var player_state := PlayerState.IDLE
var input_direction := Vector2.ZERO
var direction := Vector3.ZERO
var head_bob_index := 0.0
var head_bob_intensity := 0.0

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	camera.fov = FOV

# Unhandled input, so menus get the first look at events (Esc closes a menu before it quits).
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_tree().quit()

	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(deg_to_rad(-event.relative.x * CAM_SENSITIVITY))
		head.rotate_x(deg_to_rad(-event.relative.y * CAM_SENSITIVITY))
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-85.0), deg_to_rad(85.0))

func _physics_process(delta: float) -> void:
	var weight := 1.0 - exp(-LERP_SPEED * delta)

	input_direction = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	update_player_state()
	update_camera(delta, weight)

	if not is_on_floor():
		velocity += get_gravity() * delta * (FALL_GRAVITY_SCALE if velocity.y < 0.0 else RISE_GRAVITY_SCALE)
	elif Input.is_action_just_pressed("jump"):
		velocity.y = JUMP_VELOCITY

	var speed := RUN_SPEED if player_state == PlayerState.RUNNING else WALK_SPEED
	if grab_tool.is_holding():
		speed *= CARRY_SPEED_SCALE

	direction = direction.lerp((transform.basis * Vector3(input_direction.x, 0.0, input_direction.y)).normalized(), weight)
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed

	move_and_slide()

func update_player_state() -> void:
	if not is_on_floor():
		player_state = PlayerState.AIR
	elif input_direction == Vector2.ZERO:
		player_state = PlayerState.IDLE
	elif Input.is_action_pressed("run"):
		player_state = PlayerState.RUNNING
	else:
		player_state = PlayerState.WALKING

func update_camera(delta: float, weight: float) -> void:
	if player_state != PlayerState.AIR:
		var running := player_state == PlayerState.RUNNING

		head.position.y = lerpf(head.position.y, RUN_HEAD_HEIGHT if running else WALK_HEAD_HEIGHT, weight)
		head_bob_intensity = HEAD_BOB_RUN_INTENSITY if running else HEAD_BOB_WALK_INTENSITY
		head_bob_index += (HEAD_BOB_RUN_SPEED if running else HEAD_BOB_WALK_SPEED) * delta

	var bob := Vector2.ZERO

	if input_direction != Vector2.ZERO:
		bob = Vector2(sin(head_bob_index * 0.5) * head_bob_intensity, sin(head_bob_index) * head_bob_intensity * 0.5)

	eyes.position.x = lerpf(eyes.position.x, bob.x, weight)
	eyes.position.y = lerpf(eyes.position.y, bob.y, weight)
