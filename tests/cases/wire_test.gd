extends TestCase
## Cables routed with 90 degree turns: corners are added between points that don't line up,
## each straight run is its own thin body (so a long L-shaped cable costs almost nothing), nothing
## collides with a cable lying on the floor, the real torch still cuts one, cutting a corner
## breaks it too, and a piece cut loose from the middle falls like scrap. Whatever is drawn below
## the ground is buried: only the risers up to the sockets are bodies, with a gland plate where
## they come out, and a blast over the buried stretch doesn't cut it. (The yard floor ends at
## +-20 m: keep test cables inside it.)

var player: Player


func make_wire(points: Array[Vector3], order := Wire.CornerOrder.X_Z_Y) -> Wire:
	var wire := Wire.new()
	wire.curve = Curve3D.new()
	for point in points:
		wire.curve.add_point(point)
	wire.corner_order = order
	level.add_child(wire)
	return wire


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	await frames(10)

	var routed := Wire.route(PackedVector3Array([Vector3(0, 0, 0), Vector3(2, 1, 3)]), Wire.CornerOrder.Z_X_Y)
	check(routed == PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0, 3), Vector3(2, 0, 3), Vector3(2, 1, 3)]),
			"corners go along the axes in the chosen order (%s)" % [routed])

	# An L across open ground at x 10..15, z 10..15.
	var wire := make_wire([Vector3(10.0, 0.03, 10.0), Vector3(15.0, 0.03, 15.0)])
	await frames(5)
	var runs := wire.get_bodies()
	var cells := 0
	var grid_cells := 0
	var thin := true
	for run in runs:
		cells += run.solid_count
		grid_cells += run.grid.size.x * run.grid.size.y * run.grid.size.z
		var size := run.grid.size
		thin = thin and [size.x, size.y, size.z].count(1) >= 2
	note("L cable: %d runs, %d voxels, %d grid cells" % [runs.size(), cells, grid_cells])
	check(runs.size() == 2 and thin, "an L-shaped cable is two straight one-voxel runs")
	check(cells == 501 and grid_cells == cells, "the runs don't overlap and cost only their own voxels")
	check(wire.conducts(), "it conducts end to end")
	check(runs.all(func(run: VoxelBody) -> bool: return run.collision_layer == PhysicsLayers.CABLES and run.collision_mask == 0),
			"cable runs are on the cable layer and collide with nothing")

	# A crate dropped on the cable lands on the floor, through it.
	var crate := spawn("res://data/props/small_crate.tres", Vector3(12.5, 0.5, 10.0))
	await frames(90)
	note("crate came to rest at %.3f m" % crate.global_position.y)
	check(crate.global_position.y < 0.01, "things lying on a cable rest on the floor, not on it")
	crate.queue_free()

	# The real torch cuts it.
	player.global_position = Vector3(12.5, 0.05, 11.0)
	player.rotation = Vector3.ZERO
	await frames(2)
	player.head.look_at(Vector3(12.5, 0.04, 10.01))
	await frames(2)
	press(InputActions.TORCH, true)
	for i in 240:
		await frames(1)
		if not wire.conducts():
			break
	press(InputActions.TORCH, false)
	check(not wire.conducts(), "the torch cuts a cable on the floor")

	# Cutting a corner breaks a cable too.
	var corner_wire := make_wire([Vector3(10.0, 0.03, 16.0), Vector3(12.0, 0.03, 18.0)])
	await frames(5)
	for run in corner_wire.get_bodies():
		run.carve_sphere(Vector3(12.01, 0.04, 16.01), 0.03)
	await frames(2)
	check(not corner_wire.conducts(), "cutting the corner breaks it")

	# Two cuts free the middle of a run: it falls as scrap onto the floor.
	var long := make_wire([Vector3(10.0, 0.3, 19.0), Vector3(14.0, 0.3, 19.0)])
	await frames(5)
	var run: VoxelBody = long.get_bodies()[0]
	run.carve_sphere(Vector3(11.0, 0.31, 19.01), 0.03)
	run.carve_sphere(Vector3(12.0, 0.31, 19.01), 0.03)
	var piece: VoxelBody = null
	for i in 60:
		await frames(1)
		for body in bodies():
			if body.preset == run.preset and not body.freeze and body.global_position.distance_to(Vector3(11.5, 0.3, 19.0)) < 1.0:
				piece = body
		if piece != null:
			break
	check(piece != null and piece.collision_layer == PhysicsLayers.WORLD, "a piece cut loose becomes scrap on the world layer")
	if piece != null:
		await frames(90)
		note("loose piece at %.3f m" % piece.global_position.y)
		check(piece.global_position.y > -0.05 and piece.global_position.y < 0.1, "and falls onto the floor")

	await buried()


func buried() -> void:
	var wire := make_wire([Vector3(10.0, 0.03, -10.0), Vector3(10.0, -0.1, -10.0), Vector3(14.0, -0.1, -14.0),
			Vector3(14.0, 0.13, -14.0)])
	await frames(5)
	var runs := wire.get_bodies()
	var above := runs.all(func(run: VoxelBody) -> bool: return run.global_position.y >= -0.001)
	var buried_length := 0.0
	for pair in wire.get_buried_route():
		buried_length += pair[0].distance_to(pair[1])
	note("buried cable: %d runs above ground, %d buried stretches (%.1f m), %d glands" % [
			runs.size(), wire.get_buried_route().size(), buried_length, wire.get_glands().size()])
	check(runs.size() == 2 and above, "only the two risers are bodies, both above ground")
	check(buried_length > 7.5 and wire.get_glands().size() == 2, "the rest is buried, with a gland where each riser comes up")
	check(wire.conducts(), "a buried cable conducts")
	Blast.detonate(level, Vector3(12.0, 0.05, -10.0), load("res://data/blasts/gas_cylinder.tres"))
	await frames(30)
	check(wire.conducts(), "a blast over the buried stretch doesn't cut it")
	var underground := make_wire([Vector3(10.0, -0.1, -16.0), Vector3(14.0, -0.1, -18.0)])
	await frames(5)
	check(underground.get_bodies().is_empty() and underground.conducts(), "a cable entirely underground conducts")
