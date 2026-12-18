extends TestCase
## Bodies colliding as blocks (collision_cell > 1): a block cut through is solid on one side
## only, so a piece and its source never start out overlapping. Before, both kept it and were
## shoved apart: loose shelving pieces flew off at up to 60 m/s. Also: small bodies and fresh
## pieces don't whirl (a crumb under the torch spun up to Jolt's 47 rad/s cap, and pieces cut
## off it were thrown at up to 15 m/s).

const SPOT := Vector3(7.0, 0.0, -19.0)
const SHELVING := "res://data/props/shelving.tres"


func run() -> void:
	await load_level()
	var player := get_tree().get_first_node_in_group(Player.GROUP) as Player
	player.global_position = Vector3(0.0, 0.05, 15.0)
	await loose_block_shelving()
	await small_bodies_dont_whirl()


func loose_block_shelving() -> void:
	await _clear()
	var preset: VoxelBodyPreset = load(SHELVING)
	var shelf := preset.create_body()
	shelf.collision_cell = 2
	preset.place(shelf, level, Transform3D(Basis.IDENTITY, SPOT))
	await frames(120)
	# A ragged cut like the torch's: neighbouring voxels cut one row apart (still severed, as
	# diagonal neighbours don't connect), so blocks along it hold voxels of both sides.
	var g := shelf.grid
	var cut := PackedInt32Array()
	for z in g.size.z:
		for x in g.size.x:
			var y := 74 + (x + z) % 2
			if g.get_cell(Vector3i(x, y, z)) != VoxelGrid.EMPTY and g.get_cell(Vector3i(x, 60, z)) != VoxelGrid.EMPTY:
				cut.append(g.index_of(Vector3i(x, y, z)))
	shelf.remove_cells(cut)
	var piece: VoxelBody = null
	for i in 60:
		await frames(1)
		for body in bodies():
			if body != shelf and body.preset == shelf.preset and body.solid_count > 300 \
					and not body.freeze and body.global_position.distance_to(SPOT) < 3.0:
				piece = body
		if piece != null:
			break
	check(piece != null, "cutting the posts frees the top section")
	if piece == null:
		shelf.queue_free()
		return
	var offset := Vector3i(((shelf.global_transform.affine_inverse() * piece.global_position) / shelf.voxel_size).round())
	check(offset.x % 2 == 0 and offset.y % 2 == 0 and offset.z % 2 == 0,
			"the piece's blocks line up with the shelf's (corner at %s voxels)" % str(offset))
	var shared := piece.get_suppressed_blocks().size() + shelf.get_suppressed_blocks().size()
	note("blocks cut through, left out on one side: %d (piece %d, shelf %d)" % [shared, piece.get_suppressed_blocks().size(), shelf.get_suppressed_blocks().size()])
	check(shared > 0, "blocks cut through belong to one side")
	var fastest := 0.0
	var start := piece.global_position
	for f in 180:
		await frames(1)
		for body in bodies():
			if body.preset == shelf.preset and not body.freeze and body.global_position.distance_to(SPOT) < 4.0:
				fastest = maxf(fastest, body.linear_velocity.length())
	note("fastest shelving body %.2f m/s; the section moved %.2f m" % [fastest, piece.global_position.distance_to(start)])
	check(fastest < 3.0, "nothing is shoved apart (fastest %.2f m/s)" % fastest)
	for body in bodies():
		if body.preset == shelf.preset and not body.freeze:
			body.queue_free()
	await frames(2)


func small_bodies_dont_whirl() -> void:
	await _clear()
	var preset: VoxelBodyPreset = load("res://data/props/scrap/rod.tres")
	var rod := preset.spawn(level, Transform3D(Basis.IDENTITY, SPOT + Vector3(0.0, 1.5, 0.0)), VoxelBodyPreset.Pivot.CENTER)
	await frames(2)
	rod.angular_velocity = Vector3(0.0, 40.0, 0.0)
	await frames(2)
	note("a %d-voxel rod set spinning at 40 rad/s spins at %.1f" % [rod.solid_count, rod.angular_velocity.length()])
	check(rod.angular_velocity.length() <= VoxelBody.SMALL_MAX_SPIN + 0.01, "a small body spins at most %.0f rad/s" % VoxelBody.SMALL_MAX_SPIN)
	rod.queue_free()
	await frames(2)


func _clear() -> void:
	for body in bodies():
		if not body.freeze and body.global_position.distance_to(SPOT) < 3.0:
			body.queue_free()
	await frames(2)
