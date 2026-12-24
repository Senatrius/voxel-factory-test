extends TestCase
## The native module (VoxelNativeBridge) gives the same results as the GDScript it replaces:
## meshes, collision boxes, paving, split pieces, cell counts, piece copies and heat. Each case
## runs once with the bridge off (GDScript, the reference) and once on.

const PRESETS := ["res://data/props/fridge.tres", "res://data/props/shelving.tres",
	"res://data/props/oil_drum.tres", "res://data/props/kit/catwalk_straight.tres", "res://data/props/pc_case.tres"]


func run() -> void:
	if OS.get_environment("VOXEL_NATIVE") == "0":
		note("VOXEL_NATIVE=0: running in GDScript, nothing to compare")
		return
	check(VoxelNativeBridge.is_available(), "the native module is loaded on this platform")
	if not VoxelNativeBridge.is_available():
		return
	seed(99)
	var grids: Array[VoxelGrid] = []
	for path: String in PRESETS:
		var preset: VoxelBodyPreset = load(path)
		grids.append(preset.get_template(0).grid)
	for i in 3:
		grids.append(_random_grid(Vector3i(37, 21, 29), 0.35 + i * 0.2))

	# What a blast does (VoxelShatter): cells in spheres, chunks, and the cells next to them.
	var blasts_same := true
	var chunks := 0
	for g in grids:
		var middle := Vector3(g.size) * 0.45
		var spheres: PackedVector4Array = [Vector4(middle.x, middle.y, middle.z, 6.3), Vector4(middle.x + 4, middle.y, middle.z - 3, 3.7), Vector4(-1, 2, 2, 5)]
		var materials := PackedByteArray()
		materials.resize(g.cells.size())
		for i in materials.size():
			materials[i] = i / 700 % 3
		var brittle := PackedByteArray()
		brittle.resize(256)
		brittle[1] = 1
		brittle[2] = 1
		var sites := PackedVector3Array()
		for i in 9:
			sites.append(middle + Vector3(randf_range(-12, 12), randf_range(-12, 12), randf_range(-12, 12)))
		var cells := _both(func() -> PackedInt32Array: return VoxelShatter.cells_in_spheres(g.cells, g.size, spheres))
		var broken := _both(func() -> Array: return VoxelShatter.chunks_of(g.cells, g.size, materials, brittle, middle, 14.5, sites))
		chunks += broken[0].size() - 1
		var body := VoxelBody.new()
		body.grid = g
		var next := _both(func() -> PackedInt32Array: return body._solid_neighbours(cells[0]))
		body.free()
		blasts_same = blasts_same and cells[0] == cells[1] and _same_arrays(broken[0], broken[1]) and next[0] == next[1]
	check(blasts_same and chunks > 20, "blasts find the same cells and break the same %d chunks" % chunks)

	# Rays through the voxels (VoxelRaycast.trace_grid): from outside, from inside, grazing.
	var traces_same := true
	var traced_hits := 0
	for g in grids:
		var size := Vector3(g.size)
		for k in 400:
			var a := Vector3(randf_range(-0.3, 1.3) * size.x, randf_range(-0.3, 1.3) * size.y, randf_range(-0.3, 1.3) * size.z)
			var b := Vector3(randf_range(-0.3, 1.3) * size.x, randf_range(-0.3, 1.3) * size.y, randf_range(-0.3, 1.3) * size.z)
			if k % 7 == 0:
				b.y = a.y
			var r := _both(func() -> Variant: return VoxelRaycast.trace_grid(g, a, b))
			if r[0] != r[1]:
				traces_same = false
			if not (r[0] as Dictionary).is_empty():
				traced_hits += 1
	note("%d of %d rays hit a voxel" % [traced_hits, grids.size() * 400])
	check(traces_same and traced_hits > 100, "grid ray walks are the same")

	var meshes_same := true
	var boxes_same := true
	for g in grids:
		var layout := VoxelChunkLayout.new(g.size)
		for ci in layout.count:
			var a := _both(func() -> Variant: return VoxelChunkMesher.build(g, layout.origin(ci), layout.extent(ci)))
			if not _same_arrays(a[0], a[1]):
				meshes_same = false
			var b := _both(func() -> Variant: return VoxelBoxBuilder.build(g, layout.origin(ci), layout.extent(ci)))
			if b[0] != b[1]:
				boxes_same = false
	check(meshes_same, "chunk meshes are identical")
	check(boxes_same, "collision boxes are identical")

	var paving_same := true
	for g in grids:
		var all := _both(func() -> Variant: return VoxelPaver.pave_all(g))
		if all[0] != all[1]:
			paving_same = false
		# Re-pave a region of an edited copy, starting from the unedited paving.
		var edited := VoxelGrid.new(g.size)
		edited.cells = g.cells.duplicate()
		for k in 40:
			edited.cells[randi() % edited.cells.size()] = 0
		var lo := Vector3i(3, 2, 4)
		var hi := (g.size - Vector3i(2, 3, 1)).max(lo + Vector3i.ONE)
		var region := _both(func() -> Variant:
			var paved := VoxelGrid.new(g.size)
			paved.cells = all[0].duplicate()
			var changed := VoxelPaver.pave_region(edited, paved, lo, hi)
			return [paved.cells, changed])
		if region[0] != region[1]:
			paving_same = false
	check(paving_same, "paving (whole grid and re-paved regions) is identical")

	var split_same := true
	var pieces_found := 0
	for g in grids:
		for mode in 3:
			var cut := VoxelGrid.new(g.size)
			cut.cells = g.cells.duplicate()
			# A slab through the middle, so there is something to split off.
			var x0 := g.size.x / 2
			var seeds := PackedInt32Array()
			for z in g.size.z:
				for y in g.size.y:
					var idx := cut.index_of(Vector3i(x0, y, z))
					cut.cells[idx] = 0
					for dx in [-1, 1]:
						var n := cut.index_of(Vector3i(x0 + dx, y, z))
						if cut.cells[n] != 0:
							seeds.append(n)
			var pins: Dictionary[int, bool] = {}
			if mode == 2:
				for k in 5:
					pins[seeds[randi() % maxi(seeds.size(), 1)] if not seeds.is_empty() else 0] = true
			var result := _both(func() -> Variant:
				var splitter := VoxelSplitter.new()
				splitter.begin(cut, seeds, mode >= 1, pins)
				while splitter.is_running():
					splitter.step(cut, Time.get_ticks_usec() + 1000000)
				return splitter.take_result())
			if result[0] != result[1]:
				split_same = false
			pieces_found += (result[0] as Array).size()
	note("%d pieces split off across the cases" % pieces_found)
	check(split_same and pieces_found > 0, "split search finds the same pieces, cell for cell")

	var copies_same := true
	for g in grids:
		var piece := PackedInt32Array()
		for i in range(0, g.cells.size(), 7):
			if g.cells[i] != 0:
				piece.append(i)
		var native: Object = VoxelNativeBridge.get_native()
		var out: Dictionary = native.copy_piece(g.cells, g.size, g.materials, g.parts, piece, 2, 0, 0)
		# Reference: what VoxelPieceBuild._copy and count_cell compute, written out.
		var lo := Vector3i(1 << 30, 1 << 30, 1 << 30)
		var hi := -lo
		for idx in piece:
			lo = lo.min(g.position_of(idx))
			hi = hi.max(g.position_of(idx))
		lo = (lo / 2) * 2   # on the block grid (coarse cell 2), as VoxelPieceBuild.align
		var size := hi - lo + Vector3i.ONE
		var cells := PackedByteArray()
		cells.resize(size.x * size.y * size.z)
		var sum := Vector3i.ZERO
		for idx in piece:
			var p := g.position_of(idx) - lo
			cells[p.x + p.y * size.x + p.z * size.x * size.y] = g.cells[idx]
			sum += g.position_of(idx)
		if out.lo != lo or out.hi != hi or out.cells != cells or out.sum != sum or out.count != piece.size():
			copies_same = false
	check(copies_same, "piece copies (bounds, cells, sums) match")

	var counts_same := true
	for g in grids:
		var counts: Dictionary = (VoxelNativeBridge.get_native() as Object).count_cells(g.cells, g.size, PackedByteArray(), PackedByteArray(), 0, 0, 2)
		var layout := VoxelChunkLayout.new(g.size)
		var chunk_counts := PackedInt32Array()
		chunk_counts.resize(layout.count)
		var sum := Vector3i.ZERO
		for i in g.cells.size():
			if g.cells[i] != 0:
				chunk_counts[layout.index_of_cell(g.position_of(i))] += 1
				sum += g.position_of(i)
		if counts.chunk_counts != chunk_counts or counts.sum != sum or counts.solid != g.count_solid():
			counts_same = false
	check(counts_same, "cell counts match")

	await _heat_matches()


func _heat_matches() -> void:
	await load_level()
	var preset: VoxelBodyPreset = load("res://data/props/fridge.tres")
	var bodies: Array[VoxelBody] = []
	for mode in 2:
		VoxelNativeBridge.enabled = mode == 1
		var body := preset.create_body()
		preset.place(body, level, Transform3D(Basis.IDENTITY, Vector3(7.0 + mode * 2.0, 0.0, -19.0)))
		bodies.append(body)
	await frames(2)
	var results := [[], []]
	for mode in 2:
		VoxelNativeBridge.enabled = mode == 1
		var heat := bodies[mode].heat
		var start := Vector3(20.5, 30.25, 34.0)
		for k in 3:
			results[mode].append(heat.add_heat(start, Vector3(0.1, -0.2, -1.0).normalized(), 6.0, 4.0, 2.0, 0.7))
		# Parts at a third of the heat (the wide nozzle on salvage), through the door and shelves.
		var slots := PackedInt32Array(range(1, bodies[mode].tags.parts.size()))
		var part_heat := VoxelBody.part_heat_scale(slots, 0.3)
		for k in 3:
			results[mode].append(heat.add_heat(Vector3(12.5, 20.25, 34.0), Vector3(0.0, 0.1, -1.0).normalized(),
					8.0, 4.0, 2.0, 0.9, part_heat))
		results[mode].append(heat.add_heat_sphere(Vector3(15.0, 50.0, 20.0), 9.0, 2.5))
		var bath := VoxelBath.new()
		bath.surface_y = 0.5
		var result := VoxelBath.Result.new()
		heat.add_bath_heat(0, 0.0, Vector3(0.0, 0.02, 0.0), bath, 0.5, result)
		results[mode].append(result.melted)
		results[mode].append(result.submerged_count)
	VoxelNativeBridge.enabled = true
	var melted := 0
	for r: Variant in results[0]:
		if r is PackedInt32Array:
			melted += (r as PackedInt32Array).size()
	check(results[0] == results[1] and melted > 50, "heat melts the same voxels (flame, sphere, bath: %d melted)" % melted)
	var worst := 0.0
	var a := bodies[0].heat
	var b := bodies[1].heat
	for ci: int in a._data:
		if not b._data.has(ci):
			worst = INF
			continue
		var da: PackedFloat32Array = a._data[ci]
		var db: PackedFloat32Array = b._data[ci]
		for i in range(0, da.size(), 2):
			worst = maxf(worst, absf(da[i] - db[i]))
	# Not exact: the two bodies are heated microseconds apart, so they have cooled a little
	# differently (heat decays with the clock).
	check(a._data.size() == b._data.size() and worst < 1e-3, "and leaves the same heat (largest difference %s)" % str(worst))
	# Heat moving into a cut-off piece (VoxelHeatField.transfer_to).
	var lo := Vector3i(8, 18, 20)
	var pieces: Array[VoxelBody] = []
	for mode in 2:
		VoxelNativeBridge.enabled = mode == 1
		var source := bodies[mode]
		var piece_grid := VoxelGrid.new(Vector3i(24, 30, 18))
		for z in piece_grid.size.z:
			for y in piece_grid.size.y:
				for x in piece_grid.size.x:
					piece_grid.set_cell(Vector3i(x, y, z), source.grid.get_cell(lo + Vector3i(x, y, z)))
		var piece := source.create_piece_body()
		piece.begin_offline_build(piece_grid, source.palette, source.tags, source.colors, source.color_offset + lo)
		source.heat.transfer_to(piece, lo)
		pieces.append(piece)
	VoxelNativeBridge.enabled = true
	var pa := pieces[0].heat
	var pb := pieces[1].heat
	var transfer_worst := 0.0
	for ci: int in pa._data:
		if not pb._data.has(ci):
			transfer_worst = INF
			continue
		var da: PackedFloat32Array = pa._data[ci]
		var db: PackedFloat32Array = pb._data[ci]
		for i in range(0, da.size(), 2):
			transfer_worst = maxf(transfer_worst, absf(da[i] - db[i]))
	check(not pa._data.is_empty() and pa._data.size() == pb._data.size() and transfer_worst < 1e-3,
			"heat moves into a cut-off piece the same way (%d hot chunks)" % pa._data.size())
	for piece in pieces:
		piece.free()
	for body in bodies:
		body.queue_free()
	await frames(1)


## [GDScript result, native result] of f.
func _both(f: Callable) -> Array:
	VoxelNativeBridge.enabled = false
	var script: Variant = f.call()
	VoxelNativeBridge.enabled = true
	var native: Variant = f.call()
	return [script, native]


func _same_arrays(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i] != b[i]:
			return false
	return true


func _random_grid(size: Vector3i, fill: float) -> VoxelGrid:
	var g := VoxelGrid.new(size)
	for i in g.cells.size():
		if randf() < fill:
			g.cells[i] = 1 + randi() % 5
	return g
