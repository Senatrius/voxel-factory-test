extends TestCase
## Collision paving (VoxelBody.collision_pave): grating and perforated sheet collide with holes up
## to two voxels across filled, so they are light flat surfaces that small things rest on. Holes
## cut wider stay open, and the paved grid stays exactly what paving the edited voxels from
## scratch gives, also next to chunk edges. Copies of a preset share their paving until edited.

const SHELVING := "res://data/props/shelving.tres"
const CATWALK := "res://data/props/kit/catwalk_straight.tres"
const SHELF_TOP := 90
const SHELF_SECOND := 62
## Where the test builds, cleared of the yard's junk first.
const SPOT := Vector3(7.0, 0.0, -19.0)


func run() -> void:
	await load_level()
	await lighter_collision()
	await cuts_keep_paving_exact(1)
	await cuts_keep_paving_exact(2)
	await catwalk_grating()


func lighter_collision() -> void:
	await _clear()
	var paved := _spawn_anchored(SHELVING, SPOT + Vector3(-1.0, 0.0, 0.0))
	var plain := _spawn_anchored(SHELVING, SPOT + Vector3(1.5, 0.0, 0.0), false)
	await frames(5)
	var paved_tris := _triangles(paved)
	var plain_tris := _triangles(plain)
	note("shelving collision: %d triangles paved, %d with its holes" % [paved_tris, plain_tris])
	check(paved_tris > 0 and paved_tris * 3 < plain_tris, "paved, a shelving collides with a fraction of the triangles")
	check(paved.get_paved_grid() != null and plain.get_paved_grid() == null, "only the paved copy keeps a paved grid")
	plain.queue_free()
	paved.queue_free()
	await frames(2)


## block: collision_cell. With blocks, paving works on the block grid (`coarse`).
func cuts_keep_paving_exact(block: int) -> void:
	await _clear()
	var cut := _spawn_anchored(SHELVING, SPOT + Vector3(-1.0, 0.0, 0.0), true, block)
	var other := _spawn_anchored(SHELVING, SPOT + Vector3(1.5, 0.0, 0.0), true, block)
	await frames(5)
	var pristine := other.get_paved_grid().count_solid()
	var vs := cut.voxel_size
	# A hole far wider than the paving closes, in the middle of the second shelf.
	var wide := Vector3(25.0, SHELF_SECOND, 12.0)
	cut.carve_sphere(cut.to_global(wide * vs), 0.12)
	# Small nicks, one at a chunk edge (chunks are 16 voxels), so paving changes across it.
	cut.carve_sphere(cut.to_global(Vector3(16.0, SHELF_TOP, 16.0) * vs), 0.02)
	cut.carve_sphere(cut.to_global(Vector3(31.5, SHELF_TOP, 5.0) * vs), 0.03)
	await frames(10)
	var source := cut.grid
	if block > 1:
		cut.sync_coarse()
		source = cut.coarse
	var fresh := VoxelGrid.new(source.size)
	fresh.cells = VoxelPaver.pave_all(source)
	var mismatched := _mismatches(cut.get_paved_grid(), fresh)
	check(mismatched == 0, "after cuts, the paved grid (%d-voxel blocks) is exactly a fresh paving (%d cells differ)" % [block, mismatched])
	check(other.get_paved_grid().count_solid() == pristine, "another copy's paving is untouched by the cuts")
	# And the collision is rebuilt from it everywhere, the chunk beyond the edge nick included.
	var expected := 0
	for ci in cut.chunks.count:
		var lo := cut.chunks.origin(ci) / block
		var hi := (cut.chunks.origin(ci) + cut.chunks.extent(ci) + Vector3i.ONE * (block - 1)) / block
		var arrays := VoxelChunkMesher.build(fresh, lo, hi - lo)
		if not arrays.is_empty():
			@warning_ignore("integer_division")
			expected += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	check(_triangles(cut) == expected, "its collision is the fresh paving's (%d triangles, %d expected)" % [_triangles(cut), expected])

	# Dropped over the wide hole, a cube falls through it onto the shelf below; the triangles
	# around it are rebuilt from the paved grid.
	var cube := _drop_cube(cut.to_global((wide + Vector3(0, 4, 0)) * vs))
	await frames(90)
	var below := cut.to_global(Vector3(0, SHELF_SECOND, 0) * vs).y
	note("cube over the wide hole at %.2f m (second shelf at %.2f m)" % [cube.global_position.y, below])
	check(cube.global_position.y < below - 0.1, "a hole cut wider than the paving stays open")
	cube.queue_free()
	cut.queue_free()
	other.queue_free()
	await frames(2)


func catwalk_grating() -> void:
	await _clear()
	var tile := _spawn_anchored(CATWALK, SPOT + Vector3(-1.0, 0.0, 0.0))
	await frames(5)
	# The deck: the highest solid voxel low in the tile's middle column.
	var g := tile.grid
	var mid := Vector3i(g.size.x / 2, 0, g.size.z / 2)
	var deck := -1
	for y in mini(g.size.y, 20):
		if g.get_cell(Vector3i(mid.x, y, mid.z)) != VoxelGrid.EMPTY:
			deck = y
	var holes := 0
	for x in range(mid.x - 4, mid.x + 4):
		for z in range(mid.z - 4, mid.z + 4):
			if g.get_cell(Vector3i(x, deck, z)) == VoxelGrid.EMPTY:
				holes += 1
	note("catwalk deck at voxel row %d, %d of 64 cells around its middle are holes" % [deck, holes])
	check(holes > 0, "the catwalk deck is grating")
	var cube := _drop_cube(tile.to_global((Vector3(mid) + Vector3(0.5, deck + 4, 0.5)) * tile.voxel_size))
	await frames(150)
	var surface := tile.to_global(Vector3(0, deck + 1, 0) * tile.voxel_size).y
	note("cube on the grating at %.3f m, deck top %.3f m, speed %.3f m/s" % [cube.global_position.y, surface, cube.linear_velocity.length()])
	check(absf(cube.global_position.y - surface) < 0.03, "a small thing rests on the grating")
	check(cube.linear_velocity.length() < 0.01, "and lies still")
	cube.queue_free()
	tile.queue_free()
	await frames(2)


## Frees loose things (the yard's junk) around SPOT, so none lie under or fall onto the test.
func _clear() -> void:
	for body in bodies():
		if not body.freeze and body.global_position.distance_to(SPOT) < 3.0:
			body.queue_free()
	await frames(2)


## Paving on its own: single voxels (block 1) unless asked, whatever the preset sets.
func _spawn_anchored(path: String, at: Vector3, pave := true, block := 1) -> VoxelBody:
	var preset: VoxelBodyPreset = load(path)
	var body := preset.create_body()
	body.anchored = true
	body.collision_pave = pave
	body.collision_cell = block
	return preset.place(body, level, Transform3D(Basis.IDENTITY, at))


func _drop_cube(at: Vector3) -> VoxelBody:
	var preset := VoxelBodyPreset.new()
	var source := VoxelHollowBoxSource.new()
	source.size = Vector3i.ONE
	source.solid = true
	preset.source = source
	preset.density = 2000.0
	return preset.spawn(level, Transform3D(Basis.IDENTITY, at), VoxelBodyPreset.Pivot.CENTER)


static func _triangles(body: VoxelBody) -> int:
	var count := 0
	for owner_id in body.get_shape_owners():
		for k in body.shape_owner_get_shape_count(owner_id):
			var shape := body.shape_owner_get_shape(owner_id, k) as ConcavePolygonShape3D
			if shape != null:
				@warning_ignore("integer_division")
				count += shape.get_faces().size() / 3
	return count


## Cells solid in one grid and empty in the other.
static func _mismatches(a: VoxelGrid, b: VoxelGrid) -> int:
	var count := 0
	var ca := a.cells
	var cb := b.cells
	for i in ca.size():
		if (ca[i] != 0) != (cb[i] != 0):
			count += 1
	return count
