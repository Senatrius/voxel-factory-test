extends TestCase
## Loading: weathered variants come from bakes that match what weathering would make now,
## bakes notice when their inputs change, and copies of a variant share the work of the first
## (counts, meshes, boxes) until they are cut.

const LOCKER := "res://data/props/locker.tres"
const DRUM := "res://data/props/oil_drum.tres"


func run() -> void:
	await load_level()
	var preset := load(LOCKER) as VoxelBodyPreset
	var bake := load(preset.get_bake_path()) as VoxelWeatheringBake
	check(bake != null and bake.key == preset.weathering.fingerprint(preset.source),
			"the locker's weathering is baked and up to date")
	if bake != null:
		var fresh := preset.weathering.weather(preset.source.build_grid(), preset.source.get_palette(),
				preset.weathering.seed_for(1), preset.source.get_protected_indices())
		check(bake.cells[1] == fresh.grid.cells and bake.palettes[1] == fresh.palette,
				"a baked variant is exactly what weathering makes")
	var changed := preset.weathering.duplicate() as VoxelWeathering
	changed.rust_amount += 0.05
	check(changed.fingerprint(preset.source) != preset.weathering.fingerprint(preset.source),
			"changing the weathering style marks the bake out of date")

	# Copies of one variant (a drum: a locker's door is split off after spawning, so its
	# cabinet always gets its own mesh).
	preset = load(DRUM) as VoxelBodyPreset
	var first := preset.create_body(null, 2)
	preset.place(first, level, Transform3D(Basis.IDENTITY, Vector3(-6.0, 0.02, -8.0)))
	var second := preset.create_body(null, 2)
	preset.place(second, level, Transform3D(Basis.IDENTITY, Vector3(-5.0, 0.02, -8.0)))
	await frames(2)
	check(second.validate() == "" and second.solid_count == first.solid_count,
			"a copy's counts come from its template and add up")
	var mesh_a := first.get_mesh_instances()[0].mesh
	var mesh_b := second.get_mesh_instances()[0].mesh
	check(mesh_a == mesh_b, "unedited copies share their meshes")
	first.carve_sphere(first.to_global(first.get_extent() * Vector3(0.5, 0.5, 0.0)), 0.06)
	await frames(2)
	check(first.get_mesh_instances()[0].mesh != mesh_a and second.get_mesh_instances()[0].mesh == mesh_b,
			"cutting one copy gives it its own mesh and leaves the others alone")

	# Spawning many: the first copy of each variant does the work.
	for path in [DRUM, LOCKER]:
		var many := load(path) as VoxelBodyPreset
		var times: Array[float] = []
		for i in 24:
			var t0 := Time.get_ticks_usec()
			@warning_ignore("integer_division")
			many.spawn(level, Transform3D(Basis.IDENTITY, Vector3(-12.0 + (i % 6) * 1.0, 0.02, 10.0 + (i / 6) * 1.0)))
			times.append((Time.get_ticks_usec() - t0) / 1000.0)
		times.sort()
		note("24 x %s: median %.2f ms, slowest %.2f ms per spawn" % [many.display_name, times[12], times[23]])
		check(times[12] < 10.0, "spawning a %s usually takes a few ms" % many.display_name)
		for body in bodies():
			if body.preset == many:
				body.queue_free()
		await frames(2)
