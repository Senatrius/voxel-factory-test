extends TestCase
## Cut the posts of an anchored shelving between its top two shelves: the top section drops a
## few cm onto the stumps and stays there, upright, with the shelf's things on it. It used to
## flip or slam down at an angle 1-1.5 s later, in about half the tries:
## - an item let go onto the falling section was seated again on the shelf below: seating is
##   kinematic, so it glided down through the section and rammed it (ContainerContents now
##   seats only what rests on the container or its contents);
## - the section went to its simple box over seated cans: the fit check read 32 contacts, all
##   taken by the touching post stumps (VoxelBodyCollision.FIT_MAX_RESULTS).

const SPOT := Vector3(7.0, 0.0, -19.0)
const SHELVING := "res://data/props/shelving.tres"
## Cut heights (voxels) and seeds of tries that went wrong before the fixes.
const TRIES: Array[Vector2i] = [Vector2i(66, 0), Vector2i(85, 3), Vector2i(70, 4), Vector2i(75, 5), Vector2i(75, 6), Vector2i(68, 10)]


func run() -> void:
	await load_level()
	var player := get_tree().get_first_node_in_group(Player.GROUP) as Player
	player.global_position = Vector3(0.0, 0.05, 15.0)
	var worst_tilt := 0.0
	var worst_spin := 0.0
	var worst_drop := 0.0
	var pieces := 0
	for t in TRIES:
		var result := await _try(t.x, t.y)
		if result.is_empty():
			continue
		pieces += 1
		worst_tilt = maxf(worst_tilt, result.tilt)
		worst_spin = maxf(worst_spin, result.spin)
		worst_drop = maxf(worst_drop, result.drop)
	note("%d tries: worst tilt %.1f deg, spin %.2f rad/s, drop %.3f m" % [pieces, worst_tilt, worst_spin, worst_drop])
	check(pieces == TRIES.size(), "every try cuts the top section free (%d of %d)" % [pieces, TRIES.size()])
	check(worst_tilt < 10.0, "it stays upright (worst %.1f deg)" % worst_tilt)
	check(worst_spin < 1.0, "it never spins up (worst %.2f rad/s)" % worst_spin)
	check(worst_drop < 0.2, "it drops onto the stumps and stays (worst %.2f m)" % worst_drop)


## Cuts the four posts at height `cut_y`, then watches the section for 4 s. {tilt, spin, drop}.
func _try(cut_y: int, try_seed: int) -> Dictionary:
	seed(try_seed * 7919 + 13)
	for body in bodies():
		if body.global_position.distance_to(SPOT) < 3.0:
			body.queue_free()
	await frames(2)
	var preset: VoxelBodyPreset = load(SHELVING)
	var shelf := preset.create_body()
	shelf.anchored = true
	preset.place(shelf, level, Transform3D(Basis.IDENTITY, SPOT))
	await frames(10)
	var g := shelf.grid
	var posts: Dictionary[Vector2i, Array] = {}
	for z in g.size.z:
		for x in g.size.x:
			if g.get_cell(Vector3i(x, cut_y, z)) != VoxelGrid.EMPTY:
				@warning_ignore("integer_division")
				var corner := Vector2i(int(x > g.size.x / 2), int(z > g.size.z / 2))
				if not posts.has(corner):
					posts[corner] = []
				posts[corner].append(Vector3(x, cut_y, z))
	var order := posts.keys()
	order.shuffle()
	for corner: Vector2i in order:
		var centre := Vector3.ZERO
		for cell: Vector3 in posts[corner]:
			centre += cell
		centre = centre / float(posts[corner].size()) + Vector3.ONE * 0.5
		shelf.carve_sphere(shelf.to_global(centre * shelf.voxel_size), 0.06)
		await frames(randi_range(5, 25))
	var piece: VoxelBody = null
	for i in 30:
		for body in bodies():
			if body != shelf and body.preset == shelf.preset and body.solid_count > 300:
				piece = body
		if piece != null:
			break
		await frames(1)
	if piece == null:
		shelf.queue_free()
		return {}
	var start := piece.global_position
	var spin := 0.0
	for f in 240:
		await frames(1)
		spin = maxf(spin, piece.angular_velocity.length())
	var result := {
		"tilt": rad_to_deg(piece.global_basis.y.angle_to(Vector3.UP)),
		"spin": spin,
		"drop": piece.global_position.distance_to(start),
	}
	piece.queue_free()
	shelf.queue_free()
	await frames(2)
	return result
