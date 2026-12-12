extends TestCase
## The building kit (stairs, catwalks, columns) as laid out in the yard's Walkways: the pieces
## line up on the grid (treads, landing lip and decks at the right heights, no gaps at the
## joins), the player walks up a 3 m flight onto the catwalk and back down with real input,
## railings keep them on the deck, things dropped on the stairs land on the real steps (the
## smooth ramp is only for the player), and the pieces can't be cut.

## The yard's 3 m flight: bottom piece at the origin, climbing +Z; tiles from z 4.5.
const FLIGHT := Vector3(-17.0, 0.0, 9.0)
const DECK := 3.0

var player: Player


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	await frames(10)
	alignment()
	await walk_up_and_down()
	await no_stalls()
	await drop_on_stairs()
	indestructible()


## Height of the first solid (world layer) surface under a point, or -1.
func floor_at(x: float, z: float, from_y := 6.0) -> float:
	var query := PhysicsRayQueryParameters3D.create(Vector3(x, from_y, z), Vector3(x, -1.0, z), PhysicsLayers.WORLD)
	var hit: Dictionary = (level as Node3D).get_world_3d().direct_space_state.intersect_ray(query)
	return (hit.position as Vector3).y if not hit.is_empty() else -1.0


func alignment() -> void:
	# Treads: 20 cm rise every 30 cm, the same through all three pieces.
	var treads := PackedStringArray()
	var off := 0
	for i in 15:
		var z := FLIGHT.z + 0.15 + 0.3 * i
		var y := floor_at(FLIGHT.x + 0.2, z, 0.2 * (i + 1) + 0.1)
		treads.append("%.2f" % y)
		if absf(y - 0.2 * (i + 1)) > 0.005:
			off += 1
	note("tread tops: %s" % ", ".join(treads))
	check(off == 0, "the flight's 15 treads climb 20 cm each, across the piece joins")
	# The landing lip and the deck it meets: level, with no gap at the join.
	var heights := PackedStringArray()
	var level_ok := true
	for z in [4.3, 4.49, 4.51, 4.7, 5.5, 6.5]:
		var y := floor_at(FLIGHT.x + 0.2, FLIGHT.z + z)
		heights.append("%.3f" % y)
		level_ok = level_ok and absf(y - DECK) < 0.005
	note("lip and deck: %s" % ", ".join(heights))
	check(level_ok, "the top tread is a lip level with the catwalk deck, no gap between")
	# Tiles meet tiles at the same height (east-west through the cross and the T).
	var seams := true
	for x in [-0.51, -0.49, 0.49, 0.51, 1.49, 1.51]:
		seams = seams and absf(floor_at(FLIGHT.x + x, FLIGHT.z + 6.2) - DECK) < 0.005
	check(seams, "catwalk tiles join level")


func walk_up_and_down() -> void:
	player.global_position = FLIGHT + Vector3(0.0, 0.05, -1.2)
	player.rotation = Vector3(0.0, PI, 0.0)
	player.head.rotation = Vector3.ZERO
	player.velocity = Vector3.ZERO
	await frames(10)
	press(InputActions.MOVE_FORWARD, true)
	var reached := -1.0
	var lowest_step := 10.0
	for i in 6 * 60:
		await frames(1)
		if reached < 0.0 and player.global_position.z > FLIGHT.z + 5.0:
			reached = i / 60.0
		if i > 30:
			lowest_step = minf(lowest_step, player.get_real_velocity().y)
	press(InputActions.MOVE_FORWARD, false)
	await frames(20)
	var top := player.global_position
	note("reached the deck after %.1f s; standing at %s, on floor %s" % [reached, top.snapped(Vector3.ONE * 0.01), player.is_on_floor()])
	check(reached > 0.0 and reached < 4.0, "the player walks up the 3 m flight onto the catwalk")
	check(absf(top.y - DECK) < 0.03 and player.is_on_floor(), "and stands on the deck")
	check(top.z < FLIGHT.z + 7.5 - 0.3, "walking on into the end of the catwalk, the railing stops them (z %.2f)" % top.z)

	# Back down.
	player.rotation = Vector3.ZERO
	await frames(2)
	press(InputActions.MOVE_FORWARD, true)
	var fastest_fall := 0.0
	for i in 5 * 60:
		await frames(1)
		fastest_fall = minf(fastest_fall, player.get_real_velocity().y)
		if player.global_position.z < FLIGHT.z - 0.8:
			break
	press(InputActions.MOVE_FORWARD, false)
	await frames(20)
	note("back down at %s, fastest drop %.1f m/s" % [player.global_position.snapped(Vector3.ONE * 0.01), fastest_fall])
	check(absf(player.global_position.y) < 0.05 and player.global_position.z < FLIGHT.z - 0.5, "and walks back down")
	# Walking at 3 m/s down a 34 degree ramp drops 2 m/s; falling off would be far faster.
	check(fastest_fall > -3.0, "following the stairs, not falling")
	player.global_position = Vector3(0.0, 0.05, 15.0)


## Walking up the 3 m flight a few ways (a little to the side, a little askew): the player
## never stops dead on the way. With the controller's floor_block_on_wall on, about half the
## climbs stalled somewhere on the ramp until the player backed off.
func no_stalls() -> void:
	var stalls := PackedStringArray()
	var offsets := [Vector2(0.0, 0.0), Vector2(0.04, 0.08), Vector2(-0.05, -0.06), Vector2(0.02, -0.1), Vector2(-0.03, 0.11), Vector2(0.06, 0.03)]
	for offset: Vector2 in offsets:
		player.global_position = FLIGHT + Vector3(offset.x, 0.05, -1.0)
		player.rotation = Vector3(0.0, PI + offset.y, 0.0)
		player.velocity = Vector3.ZERO
		await frames(10)
		press(InputActions.MOVE_FORWARD, true)
		var slow := 0
		for i in 5 * 60:
			await frames(1)
			var p := player.global_position
			var flat := Vector2(player.get_real_velocity().x, player.get_real_velocity().z).length()
			slow = slow + 1 if i > 15 and flat < 0.5 and p.z < FLIGHT.z + 4.5 else 0
			if slow == 6:
				stalls.append("at %.2f m up" % p.y)
			if p.z > FLIGHT.z + 5.0:
				break
		press(InputActions.MOVE_FORWARD, false)
		await frames(5)
	note("%d climbs, stalls: %s" % [offsets.size(), ", ".join(stalls) if not stalls.is_empty() else "none"])
	check(stalls.is_empty(), "walking up the flight never stops dead")
	player.global_position = Vector3(0.0, 0.05, 15.0)


## A tin can dropped on the middle of the flight lands on a real step (or tumbles down to the
## floor): the player's ramp doesn't catch it.
func drop_on_stairs() -> void:
	var can := spawn("res://data/props/tin_can.tres", FLIGHT + Vector3(0.1, 2.0, 2.1))
	await frames(150)
	var lowest := can.global_position
	for corner in 8:
		var p := can.global_transform * (Vector3(corner & 1, (corner >> 1) & 1, (corner >> 2) & 1) * can.get_extent())
		if p.y < lowest.y:
			lowest = p
	# The ramp's surface over the flight: 1 cm above the nosing line (20 cm up per 30 cm along).
	var ramp := 0.2 + (lowest.z - FLIGHT.z) * 2.0 / 3.0 + 0.01
	note("can's lowest point at %.3f m, the player's ramp there at %.3f m" % [lowest.y, ramp])
	# Its tilted box's corners measure loosely (perched on a nosing: ~2 cm under the ramp); what
	# counts is that it can't touch the ramp at all, and lies below it.
	check((can.collision_mask & PhysicsLayers.PLAYER_CLIP) == 0 and lowest.y < ramp and can.linear_velocity.length() < 0.05,
			"a can dropped on the stairs comes to rest on the steps, under the player's ramp")
	can.queue_free()


func indestructible() -> void:
	var pieces := 0
	var cut := 0
	for body in bodies():
		if body.preset != null and body.preset.resource_path.contains("/kit/"):
			pieces += 1
			cut += body.carve_sphere(body.global_transform * (body.get_extent() * 0.5), 0.1)
	check(pieces > 30 and cut == 0, "the %d kit pieces in the yard can't be cut" % pieces)
