extends TestCase
## Ladders (LadderSegment pieces, LadderClimber), on the yard's ladder up to the 3 m platform
## and on a short one without a landing. All with real input: walk into it facing it and climb
## up with W, stepping off onto the landing at the top; "[E] Climb down" from the landing and S
## down to the floor, stepping off; jump lets go; walking backwards into one doesn't grab it;
## something held drops; hands are put away while climbing; a ladder without a landing stops
## the climber below its top; a blocked landing keeps them on the ladder; a blast knocks them off;
## the 6 m caged ladder up the yard's lookout goes all the way up and down without the cage
## getting in the way.

## The yard's ladder: its foot (wall side) and the landing it leads to.
const LADDER := Vector3(-17.0, 0.0, 16.5)
const DECK := 3.0
## Where the climber's feet are held: 0.62 m out from the ladder's wall line.
const LINE := Vector3(-17.0, 0.0, 17.12)
const EXIT := Vector3(-17.0, 3.0, 16.0)

var player: Player


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	await frames(10)
	await climb_up()
	await climb_down()
	await let_go()
	await backwards()
	await drops_held()
	await no_landing()
	await blocked()
	await knocked_off()
	await tower()


func stand(at: Vector3, yaw: float) -> void:
	press(InputActions.MOVE_FORWARD, false)
	press(InputActions.MOVE_BACK, false)
	if player.climber.is_active():
		player.climber.let_go()
	player.global_position = at
	player.rotation = Vector3(0.0, yaw, 0.0)
	player.head.rotation = Vector3.ZERO
	player.velocity = Vector3.ZERO
	await frames(10)


func climb_up() -> void:
	# Facing the ladder (-Z) from the open side, walking in.
	await stand(LINE + Vector3(0.0, 0.05, 1.2), 0.0)
	press(InputActions.MOVE_FORWARD, true)
	var mounted_at := -1.0
	var off_line := 0.0
	var holstered := false
	var stepped_off_at := -1.0
	for i in 6 * 60:
		await frames(1)
		var t := i / 60.0
		if player.climber.is_climbing():
			if mounted_at < 0.0:
				mounted_at = t
			holstered = holstered or (player.torch.holstered and player.grab.holstered)
			off_line = maxf(off_line, Vector2(player.global_position.x - LINE.x, player.global_position.z - LINE.z).length())
		if mounted_at >= 0.0 and stepped_off_at < 0.0 and not player.climber.is_active():
			stepped_off_at = t
			break
	press(InputActions.MOVE_FORWARD, false)
	await frames(20)
	var at := player.global_position
	note("grabbed the ladder after %.2f s, stepped off at %.2f s at %s; strayed %.3f m off its line" % [mounted_at, stepped_off_at, at.snapped(Vector3.ONE * 0.01), off_line])
	check(mounted_at >= 0.0 and mounted_at < 1.0, "walking into the ladder facing it grabs it")
	check(holstered, "the torch and grab are put away while climbing")
	check(off_line < 0.03, "the climber stays on the ladder's line")
	check(stepped_off_at > 0.0 and stepped_off_at < 4.0, "holding W climbs up and steps off at the top")
	check(absf(at.y - DECK) < 0.03 and player.is_on_floor() and Vector2(at.x - EXIT.x, at.z - EXIT.z).length() < 0.15,
			"onto the landing's deck")
	check(not player.torch.holstered and not player.grab.holstered, "hands back afterwards")


func climb_down() -> void:
	# On the landing, facing the ladder (+Z), looking at its top.
	await stand(EXIT + Vector3(0.0, 0.05, -0.3), PI)
	var top := player.global_position.y
	var handle := (_segment_near(LADDER + Vector3(0.0, 2.5, 0.0)).down_handle as Node3D).global_position
	player.head.look_at(handle)
	await frames(3)
	check(player.interact.get_prompt() == "[E] Climb down", "from the landing the ladder offers to climb down ('%s')" % player.interact.get_prompt())
	await tap(InputActions.INTERACT)
	await frames(50)
	check(player.climber.is_climbing() and player.global_position.y < top - 0.3, "E swings the player onto the ladder")
	press(InputActions.MOVE_BACK, true)
	var off_at := -1.0
	for i in 5 * 60:
		await frames(1)
		if not player.climber.is_active():
			off_at = i / 60.0
			break
	press(InputActions.MOVE_BACK, false)
	await frames(20)
	note("off the ladder after %.2f s at %s" % [off_at, player.global_position.snapped(Vector3.ONE * 0.01)])
	check(off_at > 0.0 and absf(player.global_position.y) < 0.03 and player.is_on_floor(),
			"holding S climbs down and steps off at the bottom")


func let_go() -> void:
	await stand(LINE + Vector3(0.0, 0.05, 0.6), 0.0)
	press(InputActions.MOVE_FORWARD, true)
	await frames(60)
	press(InputActions.MOVE_FORWARD, false)
	var height := player.global_position.y
	check(player.climber.is_climbing() and height > 0.5, "partway up (%.2f m)" % height)
	await tap(InputActions.JUMP)
	await frames(90)
	note("let go at %.2f m, landed at %s" % [height, player.global_position.snapped(Vector3.ONE * 0.01)])
	check(not player.climber.is_active() and absf(player.global_position.y) < 0.03 and player.global_position.z > LINE.z + 0.1,
			"jump lets go, away from the ladder, down to the floor")


func backwards() -> void:
	# Facing away from the ladder, backing into it.
	await stand(LINE + Vector3(0.0, 0.05, 0.6), PI)
	press(InputActions.MOVE_BACK, true)
	await frames(60)
	press(InputActions.MOVE_BACK, false)
	check(not player.climber.is_active(), "backing into a ladder doesn't grab it")


func drops_held() -> void:
	await stand(LINE + Vector3(0.0, 0.05, 1.3), 0.0)
	var can := spawn("res://data/props/tin_can.tres", player.global_position + Vector3(0.0, 0.0, -0.8))
	await frames(20)
	player.head.look_at(can.global_transform * (can.get_extent() * 0.5))
	await frames(2)
	press(InputActions.GRAB, true)
	await frames(10)
	var held := player.grab.held == can
	player.head.rotation = Vector3.ZERO
	press(InputActions.MOVE_FORWARD, true)
	await frames(60)
	press(InputActions.MOVE_FORWARD, false)
	press(InputActions.GRAB, false)
	check(held and player.climber.is_active() and player.grab.held == null, "grabbing the ladder drops what was held")
	can.queue_free()


func no_landing() -> void:
	var foot := Vector3(-19.0, 0.0, 6.0)
	for k in ["ladder_bottom", "ladder_mid"]:
		var preset: VoxelBodyPreset = load("res://data/props/kit/%s.tres" % k)
		var body := preset.create_body()
		body.anchored = true
		preset.place(body, level, Transform3D(Basis.IDENTITY, foot + Vector3.UP * (1.0 if k == "ladder_mid" else 0.0)), VoxelBodyPreset.Pivot.ORIGIN)
	await frames(10)
	await stand(foot + Vector3(0.0, 0.05, 1.6), 0.0)
	press(InputActions.MOVE_FORWARD, true)
	await frames(3 * 60)
	press(InputActions.MOVE_FORWARD, false)
	var feet := player.global_position.y
	note("2 m ladder without a landing: feet stopped at %.2f m" % feet)
	check(player.climber.is_climbing() and absf(feet - (2.0 - LadderClimber.HEAD_ROOM)) < 0.03,
			"a ladder without a landing stops the climber a metre below its top")


func blocked() -> void:
	var crate := spawn("res://data/props/small_crate.tres", EXIT + Vector3(0.0, 0.02, 0.0))
	await frames(30)
	await stand(LINE + Vector3(0.0, 0.05, 1.2), 0.0)
	press(InputActions.MOVE_FORWARD, true)
	await frames(4 * 60)
	var stuck := player.climber.is_climbing()
	var hint := player.climber.hint
	crate.queue_free()
	await frames(60)
	press(InputActions.MOVE_FORWARD, false)
	await frames(20)
	check(stuck and hint.contains("in the way"), "a crate where they would step off keeps the climber on the ladder ('%s')" % hint)
	check(not player.climber.is_active() and absf(player.global_position.y - DECK) < 0.03, "once it's gone they step off")


func knocked_off() -> void:
	await stand(LINE + Vector3(0.0, 0.05, 0.6), 0.0)
	# Still holding W when the blast hits: they don't grab straight back on.
	press(InputActions.MOVE_FORWARD, true)
	await frames(50)
	player.knockback(Vector3(0.0, 1.0, 3.0))
	await frames(2)
	check(not player.climber.is_active(), "a blast's knockback knocks the climber off")
	press(InputActions.MOVE_FORWARD, false)
	await frames(90)


## The lookout: plain pieces to 2 m, caged above, up the east side (+X) to a deck at 6 m.
func tower() -> void:
	var line := Vector3(-11.38, 0.0, 13.0)
	var exit := Vector3(-12.5, 6.0, 13.0)
	await stand(line + Vector3(1.2, 0.05, 0.0), PI / 2.0)
	press(InputActions.MOVE_FORWARD, true)
	var off_line := 0.0
	var off_at := -1.0
	var climbed := false
	for i in 8 * 60:
		await frames(1)
		if player.climber.is_climbing():
			climbed = true
			off_line = maxf(off_line, Vector2(player.global_position.x - line.x, player.global_position.z - line.z).length())
		elif climbed and not player.climber.is_active():
			off_at = i / 60.0
			break
	press(InputActions.MOVE_FORWARD, false)
	await frames(20)
	var at := player.global_position
	note("6 m caged ladder: up and off after %.2f s at %s, strayed %.3f m" % [off_at, at.snapped(Vector3.ONE * 0.01), off_line])
	check(off_at > 0.0 and absf(at.y - exit.y) < 0.03 and Vector2(at.x - exit.x, at.z - exit.z).length() < 0.15 and off_line < 0.03,
			"up the 6 m caged ladder onto the lookout, the cage never in the way")
	# And back down.
	await stand(exit + Vector3(-0.3, 0.05, 0.0), -PI / 2.0)
	var top_segment := _segment_near(Vector3(-12.0, 5.0, 13.0))
	player.head.look_at(top_segment.down_handle.global_position)
	await frames(3)
	await tap(InputActions.INTERACT)
	await frames(50)
	press(InputActions.MOVE_BACK, true)
	var down_at := -1.0
	for i in 8 * 60:
		await frames(1)
		if not player.climber.is_active():
			down_at = i / 60.0
			break
	press(InputActions.MOVE_BACK, false)
	await frames(20)
	note("and down in %.2f s" % down_at)
	check(down_at > 0.0 and absf(player.global_position.y) < 0.03, "and back down to the floor")


func _segment_near(point: Vector3) -> LadderSegment:
	var best: LadderSegment = null
	for node in get_tree().get_nodes_in_group(LadderSegment.GROUP):
		var segment := node as LadderSegment
		if best == null or segment.get_foot().distance_to(point) < best.get_foot().distance_to(point):
			best = segment
	return best
