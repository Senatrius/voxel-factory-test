class_name LadderSegment
extends Node3D
## One piece of ladder (see LadderFeature), on its prop's body. Positions are in the body's
## local space (meters); the body is upright. The climber uses segments joined into a Ladder.
## Offers "[E] Climb" on the rungs to someone on the ladder's side and, on a top piece, "[E]
## Climb down" on the top rung to someone on the landing; neither while climbing.

const GROUP := &"ladder_segments"
## Segments whose lines are this close (m, across) and whose stretches meet within this (m, up)
## are one ladder.
const JOIN_DISTANCE := 0.05

## The climb line (y ignored), and the stretch of it this piece covers (feet heights).
var line := Vector3.ZERO
var bottom := 0.0
var top := 1.0
var has_exit := false
## Where the climber steps off onto the landing.
var exit := Vector3.ZERO

var body: VoxelBody
var climb_handle: Interactable
var down_handle: Interactable
var _player: Player


func _ready() -> void:
	body = get_parent() as VoxelBody
	add_to_group(GROUP)
	climb_handle = Interactable.new()
	climb_handle.name = "ClimbHandle"
	climb_handle.prompt = "Climb"
	add_child(climb_handle)
	# On the rungs, halfway up this piece; offered anywhere on them.
	climb_handle.position = Vector3(line.x, (bottom + top) * 0.5, 0.18)
	climb_handle.reach = (top - bottom) * 0.5 + 0.1
	climb_handle.interacted.connect(func(by: Node) -> void: _on_climb(by, false))
	if has_exit:
		down_handle = Interactable.new()
		down_handle.name = "ClimbDownHandle"
		down_handle.prompt = "Climb down"
		add_child(down_handle)
		# The top rung, level with the landing: what someone there looks at through the gap.
		down_handle.position = Vector3(line.x, top - 0.01, 0.16)
		down_handle.reach = 0.6
		down_handle.interacted.connect(func(by: Node) -> void: _on_climb(by, true))


func _physics_process(_delta: float) -> void:
	if _player == null:
		_player = get_tree().get_first_node_in_group(Player.GROUP) as Player
		if _player == null:
			return
	var free := not _player.climber.is_active()
	var on_landing := has_exit and is_on_landing(_player.global_position)
	climb_handle.enabled = free and not on_landing
	if down_handle != null:
		down_handle.enabled = free and on_landing


## Whether feet at `point` stand on this top piece's landing (behind the ladder, at its level).
func is_on_landing(point: Vector3) -> bool:
	var exit_at := get_exit()
	return point.y > exit_at.y - 0.3 and (point - get_foot()).dot(get_front()) < 0.0


## The climb line's foot (world), the ladder's up and the side the climber is on (world).
func get_foot() -> Vector3:
	return body.global_transform * Vector3(line.x, bottom, line.z)


func get_head() -> Vector3:
	return body.global_transform * Vector3(line.x, top, line.z)


func get_front() -> Vector3:
	return body.global_basis.z.normalized()


func get_exit() -> Vector3:
	return body.global_transform * exit


## The ladder this segment belongs to: every segment on the same line, joined end to end.
func get_ladder() -> Ladder:
	var mine := get_foot()
	var stack: Array[LadderSegment] = []
	for node in get_tree().get_nodes_in_group(GROUP):
		var other := node as LadderSegment
		var foot := other.get_foot()
		if Vector2(foot.x - mine.x, foot.z - mine.z).length() < JOIN_DISTANCE:
			stack.append(other)
	stack.sort_custom(func(a: LadderSegment, b: LadderSegment) -> bool: return a.get_foot().y < b.get_foot().y)
	# The run of segments that touch end to end, through this one.
	var index := stack.find(self)
	var first := index
	while first > 0 and absf(stack[first - 1].get_head().y - stack[first].get_foot().y) < JOIN_DISTANCE:
		first -= 1
	var last := index
	while last < stack.size() - 1 and absf(stack[last].get_head().y - stack[last + 1].get_foot().y) < JOIN_DISTANCE:
		last += 1
	return Ladder.new(stack.slice(first, last + 1))


func _on_climb(by: Node, from_top: bool) -> void:
	var player := by as Player
	if player != null:
		player.climber.mount(get_ladder(), from_top)


## A whole ladder: its segments bottom to top.
class Ladder:
	var segments: Array[LadderSegment]

	func _init(p_segments: Array[LadderSegment]) -> void:
		segments = p_segments

	## Lowest and highest feet heights on it (world).
	func get_bottom() -> float:
		return segments[0].get_foot().y

	func get_top() -> float:
		return segments[-1].get_head().y

	## The climb line at a height (world).
	func line_at(height: float) -> Vector3:
		var foot := segments[0].get_foot()
		return Vector3(foot.x, height, foot.z)

	func get_front() -> Vector3:
		return segments[0].get_front()

	## Whether the top piece lets the climber off onto a landing, and where.
	func has_exit() -> bool:
		return segments[-1].has_exit

	func get_exit() -> Vector3:
		return segments[-1].get_exit()

	func is_valid() -> bool:
		for segment in segments:
			if not is_instance_valid(segment):
				return false
		return not segments.is_empty()
