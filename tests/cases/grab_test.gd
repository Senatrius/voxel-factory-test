extends TestCase
## Grabbing with the real GrabTool: light things lift and follow the view, heavier things only
## drag along the ground, much heavier things don't budge and the grip breaks, and letting go
## while swinging throws.

var player: Player


func press_grab(pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = InputActions.GRAB
	event.pressed = pressed
	Input.parse_input_event(event)


## Points the player's view: yaw around Y, pitch of the head (negative looks down).
func look(yaw: float, pitch: float) -> void:
	player.rotation.y = yaw
	player.head.rotation.x = pitch


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	var grab := player.grab
	await frames(60)  # the head settles to standing height
	var start := player.global_position
	note("lift %.0f kg, drag about %.0f kg" % [grab.get_lift_mass(), grab.get_drag_mass()])

	# Light: a small crate on the floor ahead.
	look(0.0, -0.9)
	var floor_spot := Vector3(start.x, 0.0, start.z - 1.43)
	var crate := spawn("res://data/props/small_crate.tres", floor_spot)
	await frames(30)
	check(grab.can_lift(crate), "a small crate (%.1f kg) is light enough to lift" % crate.mass)
	press_grab(true)
	await frames(2)
	check(grab.held == crate, "grabbing the crate under the crosshair")
	look(0.0, 0.0)
	await frames(90)
	check(crate.global_position.y > 1.0, "the crate lifts to eye level (%.2f m)" % crate.global_position.y)
	# Swing the view and let go mid-swing: it flies off.
	for i in 6:
		look(i * 0.12, 0.0)
		await frames(1)
	press_grab(false)
	await frames(1)
	check(not grab.is_holding(), "releasing lets go")
	check(crate.linear_velocity.length() > 2.0, "letting go mid-swing throws (%.1f m/s)" % crate.linear_velocity.length())
	crate.queue_free()
	await frames(60)

	# Heavier than the lift: a solid steel block drags along the floor.
	look(0.0, -0.9)
	var block := spawn("res://data/props/steel_block.tres", floor_spot)
	await frames(30)
	check(not grab.can_lift(block) and grab.can_drag(block), "a steel block (%.0f kg) can be dragged, not lifted" % block.mass)
	var block_start := block.global_position
	press_grab(true)
	await frames(2)
	check(grab.held == block, "grabbing the block")
	for i in 40:
		look(i * 0.015, -0.9)
		await frames(1)
	await frames(30)
	var moved := Vector2(block.global_position.x - block_start.x, block.global_position.z - block_start.z).length()
	note("block moved %.2f m sideways, now %.2f m up; walking speed x%.2f" % [moved, block.global_position.y, grab.get_speed_scale()])
	check(moved > 0.3, "the block follows the view along the ground")
	check(block.global_position.y < 0.2, "the block stays on the ground")
	check(grab.get_speed_scale() < 1.0, "dragging slows the player")
	press_grab(false)
	await frames(2)
	block.queue_free()

	# Far too heavy: the old safe.
	var safe := level.get_node("Safe") as VoxelBody
	var safe_center := safe.global_transform * (safe.get_extent() * 0.5)
	player.global_position = Vector3(safe_center.x, 0.05, safe_center.z + 1.6)
	look(0.0, -0.8)
	await frames(10)
	check(not grab.can_drag(safe), "the safe (%.0f kg) is too heavy to move" % safe.mass)
	var safe_start := safe.global_position
	press_grab(true)
	await frames(2)
	check(grab.held == safe, "grabbing the safe")
	for i in 40:
		look(i * 0.03, -0.8)
		await frames(1)
	await frames(40)
	note("safe moved %.2f m; hint '%s'" % [safe.global_position.distance_to(safe_start), grab.hint])
	check(safe.global_position.distance_to(safe_start) < 0.1, "the safe doesn't budge")
	check(not grab.is_holding(), "the grip breaks when it can't follow")
	press_grab(false)
	await frames(2)
	await extraction(start)


## Holding the compressor of an AC unit while its brackets and pipes are cut: the grab moves to
## the freed compressor, which then lifts.
func extraction(start: Vector3) -> void:
	var grab := player.grab
	var compressor: VoxelPart = load("res://data/parts/compressor.tres")
	player.global_position = start
	look(0.0, 0.0)
	await frames(5)
	# An AC unit on the floor ahead, its casing opened above and in front of the compressor.
	# The compressor fills the unit's width, so the side wall next to it goes too (x 39):
	# left in, a slight tilt on the way up wedged the compressor against it (about 1 run in 5).
	var ac := spawn("res://data/props/ac_unit.tres", start + Vector3(-0.3, 0.0, -1.2))
	await frames(20)
	var opening := []
	for y in range(17, 32):
		for x in range(27, 40):
			for z in range(5, 21):
				opening.append(Vector3i(x, y, z))
	cut(ac, opening, 0.012)
	await frames(30)
	player.head.look_at(ac.to_global(Vector3(33.5, 16.5, 12.5) * ac.voxel_size))
	await frames(1)
	press_grab(true)
	await frames(2)
	var slot := ac.tags.parts.find(compressor)
	check(grab.held == ac, "grabbing the compressor inside the unit")
	var feet := []
	for x in [29, 30, 34, 35]:
		for z in range(7, 14):
			feet.append(Vector3i(x, 4, z))
	cut(ac, feet + [Vector3i(31, 19, 9), Vector3i(27, 9, 6)])
	await frames(60)
	var freed := grab.is_holding() and grab.held != ac and grab.held.get_part_integrity(slot) > 0.9
	check(freed, "the freed compressor stays in your grip")
	if freed:
		var part := grab.held
		# Reel it in with the wheel and look up over the unit, so it comes straight out the top.
		var above := part.global_transform * part.center_of_mass
		above.y = 1.3
		var reel := player.camera.global_position.distance_to(above)
		while grab._distance > reel + 0.1:
			var event := InputEventAction.new()
			event.action = InputActions.HOLD_CLOSER
			event.pressed = true
			Input.parse_input_event(event)
			await frames(1)
		player.head.look_at(above)
		await frames(90)
		note("lifted the compressor (%.1f kg) to %.2f m" % [part.mass, part.global_position.y])
		check(grab.held == part and part.global_position.y > 0.8, "and lifts out of the unit when you look up")
	press_grab(false)
