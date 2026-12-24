class_name Player
extends CharacterBody3D
## First-person player: walking, running, jumping, mouse look and head bob. The tools under the
## camera (TorchTool, GrabTool, InteractTool, ScreenPointer, ScannerTool, ThrowTool) do the work; other
## systems find the player through GROUP. The torch is put away while the scanner is out.
## Dragging something heavy slows the player down (GrabTool.get_speed_scale). Blasts shake the
## camera (add_shake) and push the player (knockback, which also knocks them off a ladder).
## On a ladder the LadderClimber moves the player instead, and the torch and grab are put away.
## Holding crouch shortens the capsule (from the top: the feet stay put) and lowers the eyes, to
## reach low shelves and get under things; letting go stands up only once the standing capsule
## is clear (a shape query of it, not a ray: one point would let the player stand up halfway
## into a shelf).
## floor_block_on_wall is off (in the scene): on, the controller now and then stopped dead
## walking up a stair ramp (about half the climbs of a 3 m flight), touching nothing else.

enum State { IDLE, WALKING, RUNNING, AIR, CLIMBING }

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
const CROUCH_HEAD_HEIGHT := 0.95
## Capsule height (m) standing and crouched (radius 0.4: 0.8 is the least a capsule can be).
const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.0
const CROUCH_SPEED := 1.6
## The standing check's capsule is this much (m) slimmer, so a wall the player leans on doesn't
## count as something overhead.
const STAND_CHECK_INSET := 0.03
const HEAD_BOB_WALK_SPEED := 14.0
const HEAD_BOB_RUN_SPEED := 22.0
const HEAD_BOB_WALK_INTENSITY := 0.05
const HEAD_BOB_RUN_INTENSITY := 0.15
## How quickly a knockback wears off on the ground and in the air (1/s).
const KNOCKBACK_GROUND_DECAY := 6.0
const KNOCKBACK_AIR_DECAY := 0.8
## How hard the player pushes loose physics objects they walk into (N). Things much heavier
## than this can lift barely move; a gate swinging free or a crate gives way.
const PUSH_FORCE := 600.0
## Speed (m/s) the player can push a loose body up to when barely moving into it: a nudge.
## Moving, they push it up to their own speed. Light things are carried along at that speed,
## heavy ones get at most PUSH_FORCE (a fixed force alone would fling a small part off at
## hundreds of m/s).
const PUSH_MIN_SPEED := 0.5
## Below this intended speed (m/s) into a body the player is only touching it, not pushing.
const PUSH_INTENT_SPEED := 0.1

var state := State.IDLE

var _input_direction := Vector2.ZERO
var _direction := Vector3.ZERO
var _head_bob_index := 0.0
var _head_bob_intensity := 0.0
var _knockback := Vector3.ZERO
var _crouched := false
var _stand_query := PhysicsShapeQueryParameters3D.new()
var _stand_shape := CapsuleShape3D.new()

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Eyes/Camera3D
@onready var torch: TorchTool = $Head/Eyes/Camera3D/TorchTool
@onready var grab: GrabTool = $Head/Eyes/Camera3D/GrabTool
@onready var interact: InteractTool = $Head/Eyes/Camera3D/InteractTool
@onready var pointer: ScreenPointer = $Head/Eyes/Camera3D/ScreenPointer
@onready var scanner: ScannerTool = $Head/Eyes/Camera3D/ScannerTool
@onready var thrower: ThrowTool = $Head/Eyes/Camera3D/ThrowTool
@onready var flashlight: Flashlight = $Head/Eyes/Camera3D/Flashlight
@onready var shake: CameraShake = $Head/Eyes/Camera3D/CameraShake
@onready var climber: LadderClimber = $LadderClimber
@onready var _eyes: Node3D = $Head/Eyes
@onready var _collision: CollisionShape3D = $CollisionShape3D
@onready var _capsule: CapsuleShape3D = _collision.shape


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group(SaveContext.GROUP)
	scanner.toggled.connect(func(_active: bool) -> void: _update_hands())
	climber.climbing_changed.connect(_on_climbing_changed)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	camera.fov = FOV
	# Each player resizes its own capsule.
	_capsule = _capsule.duplicate()
	_collision.shape = _capsule
	_stand_shape.radius = _capsule.radius - STAND_CHECK_INSET
	_stand_shape.height = STAND_HEIGHT - STAND_CHECK_INSET
	_stand_query.shape = _stand_shape
	_stand_query.collision_mask = collision_mask


func save_state(_context: SaveContext) -> Dictionary:
	return {
		"position": global_position, "yaw": rotation.y, "pitch": head.rotation.x,
		"crouched": _crouched, "torch_tip": torch.get_tip().resource_path,
		"flashlight": flashlight.is_on(), "charges": thrower.save_state(),
	}


## Someone saved on a ladder is not on it any more: they start where they hung, and drop.
func load_state(state: Dictionary, _context: SaveContext) -> void:
	global_position = state.get("position", global_position)
	rotation.y = state.get("yaw", rotation.y)
	head.rotation.x = state.get("pitch", head.rotation.x)
	if state.get("crouched", false):
		# Maybe under something: they stand up by themselves once there is room.
		_set_crouched(true)
	for tip in torch.tips:
		if tip.resource_path == state.get("torch_tip", ""):
			torch.use_tip(tip)
	thrower.load_state(state.get("charges", {}))
	if state.get("flashlight", false) != flashlight.is_on():
		flashlight.toggle()
	reset_physics_interpolation()


func is_crouched() -> bool:
	return _crouched


## Stands up if there is room overhead. Returns whether the player is standing.
func stand_up() -> bool:
	if _crouched and _can_stand():
		_set_crouched(false)
	return not _crouched


## Screen shake, 0..1 (adds up, wears off).
func add_shake(amount: float) -> void:
	shake.add_trauma(amount)


## Shoves the player (m/s), e.g. away from a blast.
func knockback(velocity_change: Vector3) -> void:
	if climber.is_active():
		climber.let_go()
	_knockback += Vector3(velocity_change.x, 0.0, velocity_change.z)
	velocity.y = maxf(velocity.y, 0.0) + velocity_change.y


# Unhandled input, so menus see events first.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	var motion := event as InputEventMouseMotion
	if motion != null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# Slower over screens, so their cursor is easier to place.
		var sensitivity := MOUSE_SENSITIVITY * pointer.get_look_scale()
		rotate_y(deg_to_rad(-motion.relative.x * sensitivity))
		head.rotate_x(deg_to_rad(-motion.relative.y * sensitivity))
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-PITCH_LIMIT_DEGREES), deg_to_rad(PITCH_LIMIT_DEGREES))


func _physics_process(delta: float) -> void:
	var weight := 1.0 - exp(-SMOOTHING * delta)

	_input_direction = Input.get_vector(InputActions.MOVE_LEFT, InputActions.MOVE_RIGHT,
			InputActions.MOVE_FORWARD, InputActions.MOVE_BACK)
	if climber.update(delta):
		state = State.CLIMBING
		_direction = Vector3.ZERO
		_update_camera(delta, weight)
		return
	if Input.is_action_pressed(InputActions.CROUCH):
		if not _crouched:
			_set_crouched(true)
	elif _crouched:
		stand_up()
	_update_state()
	_update_camera(delta, weight)

	if not is_on_floor():
		velocity += get_gravity() * delta * (FALL_GRAVITY_SCALE if velocity.y < 0.0 else RISE_GRAVITY_SCALE)
	elif Input.is_action_just_pressed(InputActions.JUMP) and not _crouched:
		velocity.y = JUMP_VELOCITY

	var speed := WALK_SPEED
	if _crouched:
		speed = CROUCH_SPEED
	elif state == State.RUNNING:
		speed = RUN_SPEED
	speed *= grab.get_speed_scale()

	var wish := (transform.basis * Vector3(_input_direction.x, 0.0, _input_direction.y)).normalized()
	_direction = _direction.lerp(wish, weight)
	velocity.x = _direction.x * speed + _knockback.x
	velocity.z = _direction.z * speed + _knockback.z
	_knockback *= exp(-(KNOCKBACK_GROUND_DECAY if is_on_floor() else KNOCKBACK_AIR_DECAY) * delta)

	# The intended motion, before move_and_slide stops it against what we walk into.
	var intended := Vector3(velocity.x, 0.0, velocity.z)
	move_and_slide()
	_push_bodies(delta, intended)


## move_and_slide treats physics objects as walls; push the ones we walked into, sideways only,
## so doors can be shoved open and crates nudged (the common CharacterBody3D pattern).
##
## Only what we try to move into: standing against something (or stepping away) still reports
## a slide collision every frame, and pushing it then made a barrel being cut walk away from
## the player.
func _push_bodies(delta: float, intended: Vector3) -> void:
	var pushed: Dictionary[RigidBody3D, bool] = {}
	var speed := maxf(Vector2(velocity.x, velocity.z).length(), PUSH_MIN_SPEED)
	for i in get_slide_collision_count():
		var collision := get_slide_collision(i)
		var body := collision.get_collider() as RigidBody3D
		if body == null or body.freeze or pushed.has(body):
			continue
		var push := -collision.get_normal()
		push.y = 0.0
		if push.length_squared() < 0.01:
			continue
		push = push.normalized()
		if intended.dot(push) < PUSH_INTENT_SPEED:
			continue
		# Up to the player's speed along the push, and never harder than PUSH_FORCE (once per body
		# per frame, however many contacts it has).
		var impulse := clampf((speed - body.linear_velocity.dot(push)) * body.mass, 0.0, PUSH_FORCE * delta)
		if impulse > 0.0:
			pushed[body] = true
			body.apply_impulse(push * impulse, collision.get_position() - body.global_position)


func _set_crouched(value: bool) -> void:
	_crouched = value
	_capsule.height = CROUCH_HEIGHT if value else STAND_HEIGHT
	_collision.position.y = _capsule.height * 0.5


## Whether the standing capsule would fit where the player is (nothing overhead).
func _can_stand() -> bool:
	_stand_query.transform = global_transform * Transform3D(Basis.IDENTITY, Vector3.UP * STAND_HEIGHT * 0.5)
	var exclude: Array[RID] = [get_rid()]
	# A held thing passes through the player, and so does one just dropped.
	for body: CollisionObject3D in grab.get_passing():
		exclude.append(body.get_rid())
	_stand_query.exclude = exclude
	return get_world_3d().direct_space_state.intersect_shape(_stand_query, 1).is_empty()


## Hands are busy with the scanner (no torch) or a ladder (no torch, nothing held).
func _update_hands() -> void:
	torch.holstered = scanner.active or climber.is_active()
	grab.holstered = climber.is_active()
	thrower.holstered = climber.is_active()


func _on_climbing_changed(active: bool) -> void:
	if active:
		grab.release()
	_update_hands()


func _update_state() -> void:
	if not is_on_floor():
		state = State.AIR
	elif _input_direction == Vector2.ZERO:
		state = State.IDLE
	elif Input.is_action_pressed(InputActions.RUN) and not _crouched:
		state = State.RUNNING
	else:
		state = State.WALKING


func _update_camera(delta: float, weight: float) -> void:
	if _crouched:
		# Down in the air too: the capsule is already short.
		head.position.y = lerpf(head.position.y, CROUCH_HEAD_HEIGHT, weight)
	if state != State.AIR:
		var running := state == State.RUNNING
		if not _crouched:
			head.position.y = lerpf(head.position.y, RUN_HEAD_HEIGHT if running else WALK_HEAD_HEIGHT, weight)
		_head_bob_intensity = HEAD_BOB_RUN_INTENSITY if running else HEAD_BOB_WALK_INTENSITY
		_head_bob_index += (HEAD_BOB_RUN_SPEED if running else HEAD_BOB_WALK_SPEED) * delta

	var bob := Vector2.ZERO
	if _input_direction != Vector2.ZERO and state != State.CLIMBING:
		bob = Vector2(sin(_head_bob_index * 0.5), sin(_head_bob_index) * 0.5) * _head_bob_intensity

	_eyes.position.x = lerpf(_eyes.position.x, bob.x, weight)
	_eyes.position.y = lerpf(_eyes.position.y, bob.y, weight)
