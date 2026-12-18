extends TestCase
## Big and see-through structures: a 200-voxel lattice pylon cut at its legs comes down as one
## piece and lands on the ground, not through it; a chain-link fence with a gate keeps the
## player out without catching them, the gate never shoves or launches the player, and when
## the gate's post is sawn off the gate stays hung on it.

const PYLON := "res://data/props/pylon.tres"
const FENCE := "res://data/props/fence.tres"

var player: Player


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	await _pylon()
	await _fence()


func _anchored(path: String, at: Vector3) -> VoxelBody:
	var preset: VoxelBodyPreset = load(path)
	var body := preset.create_body()
	body.anchored = true
	return preset.place(body, level, Transform3D(Basis.IDENTITY, at), VoxelBodyPreset.Pivot.MIN_CORNER)


func _press(action: StringName, on: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = on
	Input.parse_input_event(event)


## Collision triangles (frozen bodies) or boxes (dynamic ones).
func _collision_size(body: VoxelBody) -> int:
	var total := 0
	for owner_id in body.get_shape_owners():
		for k in body.shape_owner_get_shape_count(owner_id):
			var shape := body.shape_owner_get_shape(owner_id, k)
			@warning_ignore("integer_division")
			total += shape.get_faces().size() / 3 if shape is ConcavePolygonShape3D else 1
	return total


func _pylon() -> void:
	var pylon := _anchored(PYLON, Vector3(12.0, 0.0, -12.0))
	await frames(5)
	note("pylon: %d voxels, %.1f m tall, %d collision triangles" % [pylon.solid_count, pylon.get_extent().y, _collision_size(pylon)])
	var vs := pylon.voxel_size
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var leg := Vector3(47.5 + sx * 20.3, 9.0, 23.5 + sz * 20.3)
			for dy in 4:
				pylon.carve_sphere(pylon.to_global((leg + Vector3(0, dy, 0)) * vs), 0.12)
				await frames(1)
	var piece: VoxelBody = null
	var slowest := 0.0
	for i in 120:
		var t0 := Time.get_ticks_usec()
		await frames(1)
		slowest = maxf(slowest, (Time.get_ticks_usec() - t0) / 1000.0)
		for body in bodies():
			# (The yard has a pylon of its own: only pieces of this one.)
			if piece == null and body.preset == pylon.preset and body != pylon and body.solid_count > 5000 \
					and body.global_position.distance_to(pylon.global_position) < 3.0:
				piece = body
	check(piece != null, "cutting the legs brings the whole tower down as one piece")
	if piece == null:
		return
	note("tower piece: %d voxels, %d collision boxes, slowest frame %.0f ms" % [piece.solid_count, _collision_size(piece), slowest])
	check(_collision_size(piece) < 1500, "its collision is built from 2-voxel blocks (%d boxes)" % _collision_size(piece))
	# Tip it over (a clear shove: 0.6 m/s at the top sometimes left it rocking back upright).
	piece.apply_impulse(Vector3(piece.mass * 1.0, 0.0, 0.0), piece.global_basis * Vector3(1.44, 5.5, 0.72))
	slowest = 0.0
	var settled := 0
	for i in 900:
		var t0 := Time.get_ticks_usec()
		await frames(1)
		slowest = maxf(slowest, (Time.get_ticks_usec() - t0) / 1000.0)
		settled = settled + 1 if piece.linear_velocity.length() < 0.2 else 0
		if i > 240 and settled > 60:
			break
	var lowest := INF
	for instance in piece.get_mesh_instances():
		lowest = minf(lowest, (instance.global_transform * instance.get_aabb()).position.y)
	note("fallen: up %s, lowest point %.2f m, speed %.2f, slowest frame %.0f ms" % [piece.global_basis.y.snapped(Vector3.ONE * 0.01), lowest, piece.linear_velocity.length(), slowest])
	check(absf(piece.global_basis.y.y) < 0.5, "pushed, it topples over")
	check(lowest > -0.1 and piece.linear_velocity.length() < 0.5, "and comes to rest on the ground, not through it")
	piece.queue_free()
	pylon.queue_free()
	await frames(2)


func _walk(from: Vector3, yaw: float, seconds: float, action := InputActions.MOVE_FORWARD) -> void:
	player.global_position = from
	player.rotation = Vector3(0.0, yaw, 0.0)
	player.velocity = Vector3.ZERO
	await frames(5)
	_press(action, true)
	await frames(int(seconds * 60.0))
	_press(action, false)
	await frames(5)


func _fence() -> void:
	# Along +x from (-12, 0, -12); its front face (the side the player is on) is near z -11.9.
	var fence := _anchored(FENCE, Vector3(-12.0, 0.0, -12.0))
	await frames(5)
	var hinge := fence.get_node("Hinge") as HingedDoor
	note("fence: %d voxels, %d collision triangles" % [fence.solid_count, _collision_size(fence)])
	check(_collision_size(fence) < 2000, "chain-link collides as 4-voxel blocks, not every wire")

	await _walk(Vector3(-11.0, 0.05, -10.5), deg_to_rad(30.0), 2.5)
	var stopped := player.global_position
	check(stopped.z > -11.6, "walking into the chain-link at an angle, the player stays in front of it")
	await _walk(stopped, deg_to_rad(30.0), 1.0, InputActions.MOVE_BACK)
	check(player.global_position.distance_to(stopped) > 0.5, "and can walk away again (not caught on the wires)")

	await _walk(Vector3(-8.14, 0.05, -10.5), 0.0, 2.0)
	check(absf(hinge.get_angle()) < deg_to_rad(2.0), "pushing a closed gate does not move it")

	# The gate opening into the player, and closing on the player standing in the gateway.
	for case in [["opening into", Vector3(-8.1, 0.05, -11.3), true], ["closing on", Vector3(-8.1, 0.05, -11.95), false]]:
		if not case[2]:
			hinge.open()
			await frames(120)
		player.global_position = case[1]
		player.velocity = Vector3.ZERO
		await frames(10)
		var start := player.global_position
		if case[2]:
			hinge.open()
		else:
			hinge.close()
		var moved := 0.0
		var spin := 0.0
		for i in 120:
			await frames(1)
			moved = maxf(moved, player.global_position.distance_to(start))
			spin = maxf(spin, hinge.door.angular_velocity.length())
		note("gate %s the player: player moved %.2f m, gate stopped at %.0f deg, fastest spin %.1f rad/s" % [case[0], moved, rad_to_deg(hinge.get_angle()), spin])
		check(moved < 0.1 and spin < 4.0, "the gate %s the player stops against them: no shove, no launch" % case[0])
		# Walk out of the way and let it finish.
		await _walk(player.global_position, 0.0, 1.0, InputActions.MOVE_BACK)
		hinge.close()
		await frames(150)
	check(absf(hinge.get_angle()) < deg_to_rad(2.0), "once clear, the gate closes")

	# Saw off the gate's post: its foot and the panel next to it. The player steps well away
	# first: the post and gate fall towards where they stood, and would come to rest on them.
	player.global_position = Vector3(0.0, 0.05, 15.0)
	var vs := fence.voxel_size
	for y in 6:
		fence.carve_sphere(fence.to_global(Vector3(159.0, y, 3.0) * vs), 0.05)
	for y in range(0, 112, 3):
		fence.carve_sphere(fence.to_global(Vector3(152.0, y, 2.0) * vs), 0.05)
	await frames(60)
	var post := hinge.get_parent() as VoxelBody
	check(post != fence and hinge.is_attached(), "the sawn-off post takes the gate's hinge with it")
	if post == fence:
		return
	# Sawn through, the post stands flush on its stump (the cut blocks belong to one side, see
	# VoxelBody._share_blocks); it used to start inside the stump's blocks and tip more easily.
	post.apply_impulse(Vector3(0.0, 0.0, post.mass * 4.0), post.global_basis * Vector3(0.06, 2.0, 0.06))
	await frames(240)
	var follows := post.global_basis.y.dot(hinge.door.global_basis.y)
	note("post fell to up %s; gate at %.0f deg, turned with the post %.3f, hinge error %.2f m" % [
			post.global_basis.y.snapped(Vector3.ONE * 0.01), rad_to_deg(hinge.get_angle()), follows, hinge.get_hinge_error()])
	# How far over it ends up is chance: sometimes it lies flat, sometimes the gate lands first
	# and props it up at 30-40 degrees. Either way the gate must have turned with it.
	check(post.global_basis.y.y < 0.9 and hinge.is_attached() and follows > 0.95 and hinge.get_hinge_error() < 0.5,
			"knocked over, the post falls with the gate still hung on it")
