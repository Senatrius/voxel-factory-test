extends TestCase
## Small scrap (data/spawn_tables/small_scrap.tres): every shape spawns as one body with a few
## collision boxes (cheap for junk lying around in numbers), comes to rest on the floor within
## a few seconds, and can be cut.

const TABLE := "res://data/spawn_tables/small_scrap.tres"
## Collision boxes a piece may have at most.
const MAX_BOXES := 40


func run() -> void:
	await load_level()
	var table: SpawnTable = load(TABLE)
	var pieces: Array[VoxelBody] = []
	for i in table.entries.size():
		var preset := table.entries[i].preset
		pieces.append(preset.spawn(level, Transform3D(Basis(Vector3.UP, 0.4 * i), Vector3(-14.0 + (i % 5) * 0.8, 0.3, -16.0 + (i / 5) * 0.8))))
	await frames(2)
	var whole := 0
	var worst_boxes := 0
	var heaviest := ""
	for piece in pieces:
		var boxes := 0
		for owner_id in piece.get_shape_owners():
			boxes += piece.shape_owner_get_shape_count(owner_id)
		if boxes > worst_boxes:
			worst_boxes = boxes
			heaviest = piece.get_display_name()
		if piece.solid_count == piece.template.solid_count:
			whole += 1
	note("most collision boxes: %s, %d" % [heaviest, worst_boxes])
	check(whole == pieces.size(), "all %d shapes spawn in one piece" % pieces.size())
	check(worst_boxes <= MAX_BOXES, "with at most %d collision boxes each (most: %d)" % [MAX_BOXES, worst_boxes])
	var rest_at := -1.0
	for i in 5 * 60:
		await frames(1)
		var moving := pieces.any(func(p: VoxelBody) -> bool: return not p.sleeping and p.linear_velocity.length() > 0.02)
		if not moving and rest_at < 0.0:
			rest_at = i / 60.0
		elif moving:
			rest_at = -1.0
	var on_floor := pieces.filter(func(p: VoxelBody) -> bool: return p.global_position.y > -0.05 and p.global_position.y < 0.3).size()
	note("all at rest from %.1f s" % rest_at)
	check(rest_at >= 0.0 and rest_at < 4.0 and on_floor == pieces.size(), "they come to rest on the floor (%d of %d)" % [on_floor, pieces.size()])
	var piece := pieces[5]
	var before := piece.solid_count
	# On the rim (its middle is the bore).
	piece.carve_sphere(piece.global_transform * (piece.get_extent() * Vector3(0.9, 0.5, 0.5)), 0.04)
	await frames(2)
	check(piece.solid_count < before, "and they can be cut (%s: %d -> %d voxels)" % [piece.get_display_name(), before, piece.solid_count])
