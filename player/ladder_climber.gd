class_name LadderClimber
extends Node
## Climbing ladders (LadderSegment pieces joined into a Ladder), for the Player it is a child
## of. While active it moves the player instead of walking (Player asks update() first).
##
## - Getting on: walk into a ladder facing it (W), or E on its rungs. At a landing, E on the top
##   of the ladder ("Climb down") swings the player onto it.
## - W climbs up, S down (whatever the player looks at), Shift faster. Gravity is off; the
##   player is held on the ladder's line and still bumps their head on things above.
## - At the top: climbing on past the landing steps off onto it, a short scripted move rather
##   than physics (nothing to snag on), if the player fits there. A ladder without a landing
##   stops them a metre below its top.
## - Getting off: S at the bottom steps off; jump lets go (a push away from the ladder); a
##   knockback (a blast) knocks them off.
## The torch and grab are put away while climbing (Player listens to climbing_changed).

signal climbing_changed(active: bool)

const SPEED := 1.6
const FAST_SPEED := 2.6
## Walking into a ladder grabs it when facing it within this angle, this close to its line (m,
## across), with feet within its stretch.
const FACING := deg_to_rad(50.0)
const REACH := 0.5
## Without a landing, feet stop this far (m) below the ladder's top (hands on the top rungs).
const HEAD_ROOM := 1.0
## With a landing, climbing up with feet this close (m) under it steps off onto it.
const EXIT_REACH := 0.45
## How hard the climber is held on the line (1/s).
const PULL := 12.0
## Scripted moves (s): onto the ladder, off at the top, down from the landing.
const MOUNT_TIME := 0.2
const DISMOUNT_TIME := 0.55
const CLIMB_DOWN_TIME := 0.6
## Letting go (jump): pushed this fast away from the ladder, and up (m/s).
const LET_GO_PUSH := 2.0
const LET_GO_LIFT := 1.5
## After letting go (or being knocked off), walking in doesn't grab a ladder for this long (s):
## still holding W, the player would be straight back on.
const REGRAB_DELAY := 0.5

## What the HUD shows while climbing.
var hint := ""

var player: Player
var _ladder: LadderSegment.Ladder
var _climbing := false
## A scripted move: the feet go along these points over _path_duration.
var _path := PackedVector3Array()
var _path_time := 0.0
var _path_duration := 0.0
## After the move: climbing (getting on) or walking (stepped off).
var _climb_after := false
## Time left before walking in grabs a ladder again (s).
var _regrab_wait := 0.0


func _ready() -> void:
	player = get_parent() as Player


## On a ladder, or getting on or off one.
func is_active() -> bool:
	return _climbing or not _path.is_empty()


## Holding on to a ladder (not getting on or off).
func is_climbing() -> bool:
	return _climbing


## The ladder being climbed, or null.
func get_ladder() -> LadderSegment.Ladder:
	return _ladder if is_active() else null


## Gets on `ladder`: from where the player stands, or from its landing (from_top).
func mount(ladder: LadderSegment.Ladder, from_top: bool) -> void:
	if is_active() or ladder == null or not ladder.is_valid():
		return
	# Climbing is done standing; no room to stand, no climbing.
	if not player.stand_up():
		return
	var feet := player.global_position
	if from_top:
		if not ladder.has_exit():
			return
		var exit := ladder.get_exit()
		var over := ladder.line_at(exit.y + 0.05)
		_begin(ladder, PackedVector3Array([feet, exit, over, ladder.line_at(_highest(ladder) - 0.1)]), CLIMB_DOWN_TIME, true)
		return
	var height := clampf(feet.y, ladder.get_bottom() + 0.02, _highest(ladder))
	_begin(ladder, PackedVector3Array([feet, ladder.line_at(height)]), MOUNT_TIME, true)


## Lets go of the ladder with a push away from it.
func let_go() -> void:
	if not is_active():
		return
	var front := _ladder.get_front() if _ladder != null and _ladder.is_valid() else Vector3.ZERO
	_end()
	_regrab_wait = REGRAB_DELAY
	player.knockback(front * LET_GO_PUSH + Vector3.UP * LET_GO_LIFT)


## Moves the player for this physics frame if climbing (or getting on or off); returns whether
## it did. Otherwise looks for a ladder the player walks into.
func update(delta: float) -> bool:
	if not _path.is_empty():
		_follow_path(delta)
		return true
	if _climbing:
		_climb()
		return true
	_regrab_wait = maxf(_regrab_wait - delta, 0.0)
	if _regrab_wait == 0.0:
		_try_walk_in()
	return false


func _climb() -> void:
	if not _ladder.is_valid():
		_end()
		return
	if Input.is_action_just_pressed(InputActions.JUMP):
		let_go()
		return
	var input := Input.get_axis(InputActions.MOVE_BACK, InputActions.MOVE_FORWARD)
	var feet := player.global_position
	var highest := _highest(_ladder)
	hint = "Climbing: W/S up and down, Space to let go"
	if input > 0.0 and feet.y >= highest - 0.02:
		input = 0.0
		if _ladder.has_exit():
			var exit := _ladder.get_exit()
			if _fits_at(exit):
				_begin(_ladder, PackedVector3Array([feet, _ladder.line_at(exit.y + 0.05), exit]), DISMOUNT_TIME, false)
				return
			hint = "Something is in the way up there"
	if input < 0.0 and (player.is_on_floor() or feet.y <= _ladder.get_bottom() - 0.25):
		_end()
		return
	var speed := FAST_SPEED if Input.is_action_pressed(InputActions.RUN) else SPEED
	var pull := (_ladder.line_at(feet.y) - feet) * PULL
	player.velocity = Vector3(pull.x, input * speed, pull.z)
	player.move_and_slide()
	if player.global_position.y > highest:
		player.global_position.y = highest


## Grabs a ladder the player walks into, facing it.
func _try_walk_in() -> void:
	if Input.get_axis(InputActions.MOVE_BACK, InputActions.MOVE_FORWARD) < 0.5:
		return
	var feet := player.global_position
	var forward := -player.global_basis.z
	forward = Vector3(forward.x, 0.0, forward.z).normalized()
	for node in get_tree().get_nodes_in_group(LadderSegment.GROUP):
		var segment := node as LadderSegment
		var foot := segment.get_foot()
		var front := segment.get_front()
		var across := Vector2(feet.x - foot.x, feet.z - foot.z).length()
		if across > REACH or feet.y < foot.y - 0.3 or feet.y > segment.get_head().y:
			continue
		# In front of it, facing it.
		if (feet - foot).dot(front) < -0.1 or forward.dot(-front) < cos(FACING):
			continue
		var ladder := segment.get_ladder()
		if feet.y > _highest(ladder):
			continue
		mount(ladder, false)
		return


func _follow_path(delta: float) -> void:
	_path_time += delta
	var t := clampf(_path_time / _path_duration, 0.0, 1.0)
	player.global_position = _point_along(smoothstep(0.0, 1.0, t))
	player.velocity = Vector3.ZERO
	if t < 1.0:
		return
	if _climb_after:
		_path.clear()
		_climbing = true
	else:
		_end()


## The point a share s (0..1) of the way along the path, by length.
func _point_along(s: float) -> Vector3:
	var total := 0.0
	for i in range(1, _path.size()):
		total += _path[i - 1].distance_to(_path[i])
	var left := s * total
	for i in range(1, _path.size()):
		var length := _path[i - 1].distance_to(_path[i])
		if left <= length and length > 0.0:
			return _path[i - 1].lerp(_path[i], left / length)
		left -= length
	return _path[-1]


func _begin(ladder: LadderSegment.Ladder, path: PackedVector3Array, duration: float, climb_after: bool) -> void:
	var was_active := is_active()
	_ladder = ladder
	_path = path
	_path_time = 0.0
	_path_duration = duration
	_climb_after = climb_after
	_climbing = false
	if not was_active:
		climbing_changed.emit(true)


func _end() -> void:
	var was_active := is_active()
	_climbing = false
	_path.clear()
	_ladder = null
	hint = ""
	if was_active:
		climbing_changed.emit(false)


## The highest the climber's feet go on `ladder`.
func _highest(ladder: LadderSegment.Ladder) -> float:
	if ladder.has_exit():
		return ladder.get_exit().y - EXIT_REACH
	return ladder.get_top() - HEAD_ROOM


## Whether the player's capsule fits standing at `feet`.
func _fits_at(feet: Vector3) -> bool:
	var shape_node := player.get_node("CollisionShape3D") as CollisionShape3D
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = shape_node.shape
	params.transform = Transform3D(Basis.IDENTITY, feet + shape_node.position + Vector3.UP * 0.03)
	params.collision_mask = player.collision_mask
	params.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_shape(params, 1).is_empty()

