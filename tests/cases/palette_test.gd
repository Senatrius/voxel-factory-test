extends TestCase
## The project palette: every model of the game is painted with it; slots give voxels their
## material without per-model lists; twins (slot + 128) mean the same; a preset can still make an
## exception; rust follows the material and only starts in seams that show; light slots glow,
## go dark with the power and on pieces cut loose. The converter moves a model painted with
## another palette over, keeping parts apart.


func run() -> void:
	await load_level()
	_models()
	_slots()
	_wear()
	_convert()
	_make_part()
	_swing()
	await _lights()


func _models() -> void:
	var palette := VoxelPalette.get_project()
	check(palette != null, "the project has a palette")
	var foreign := VoxelPaletteConverter.check("res://assets")
	check(foreign.is_empty(), "every model is painted with it %s" % [foreign])
	var strip := Image.load_from_file("res://tools/palette/scrap_palette.png")
	var same := strip.get_width() == 256
	for slot in range(1, 256):
		same = same and palette.matches(slot, strip.get_pixel(slot - 1, 0))
	check(same, "the image for MagicaVoxel has the same colours")
	var seen := {}
	var once := true
	for group in palette.groups:
		for slot in group.slots:
			once = once and not seen.has(slot) and slot < VoxelPalette.TWIN_OFFSET
			seen[slot] = true
	check(once, "no slot is in two groups")


func _slots() -> void:
	var palette := VoxelPalette.get_project()
	check(palette.get_group(49).material.display_name == "Copper", "slot 49 is copper")
	check(palette.get_group(49 + 128) == palette.get_group(49), "so is its twin, 177")
	var source := VoxelModelSource.new()
	source.model = _model({Vector3i(0, 0, 0): 49, Vector3i(1, 0, 0): 9, Vector3i(2, 0, 0): 60})
	var map := source.get_material_map()
	check(map[49].display_name == "Copper" and map[60].display_name == "Rubber" and not map.has(9),
			"a model gets its materials from its slots; paint is the default steel")
	source.materials = {60: load("res://data/materials/glass.tres")}
	check(source.get_material_map()[60].display_name == "Glass", "a preset can make an exception")
	source.materials = {49: null}
	check(not source.get_material_map().has(49), "also back to the default")


## A box with a one-voxel panel on its front, in another slot.
func _wear() -> void:
	var worn: VoxelWeathering = load("res://data/weathering/rusty_metal.tres").duplicate()
	worn.rust_amount = 0.8
	worn.pitting = 0.0
	worn.grime_amount = 0.0
	var rusty := {}
	for slot: int in [9, 49, 58, 74, 97]:
		rusty[slot] = _changed(worn, _panel_model(slot, slot))
	note("share of voxels rust or corrosion recoloured: %s" % rusty)
	check(rusty[74] == 0.0 and rusty[97] == 0.0, "glass and lights stay as painted")
	var brown := {}
	for slot: int in [9, 49, 58]:
		brown[slot] = _rust(worn, _panel_model(slot, slot))
	note("share in rust colours: %s" % brown)
	check(brown[9] > 0.01 and brown[49] == 0.0 and brown[58] == 0.0, "painted steel rusts; copper and plastic don't")
	# The developer's report: a panel in another paint on a painted box rusted through.
	var same := _rust(worn, _panel_model(9, 9))
	var other := _rust(worn, _panel_model(9, 17))
	note("rust with a panel in the body's paint %.3f, in another paint %.3f" % [same, other])
	check(is_equal_approx(same, other), "a panel in another paint rusts no more than one in the body's")


func _convert() -> void:
	var path := "user://palette_test.vox"
	# A palette of its own: 1 blue-grey body, 2 the same blue-grey for a door, 3 copper wire.
	var colors: Array[Color] = [Color("52707c"), Color("53717d"), Color("c47642")]
	_write_vox(path, [Vector4i(0, 0, 0, 1), Vector4i(1, 0, 0, 1), Vector4i(2, 0, 0, 2), Vector4i(3, 0, 0, 3)], colors)
	var door := VoxelPart.new()
	var source := VoxelModelSource.new()
	source.parts = {2: door}
	source.materials = {3: load("res://data/materials/copper.tres")}
	var converter := VoxelPaletteConverter.new()
	var owner := {}
	var users := [{"path": "", "source": source}]
	var body_slot := converter._pick(colors[0], null, true, "", owner)
	owner[body_slot] = ""
	var door_slot := converter._pick(colors[1], null, true, VoxelPaletteConverter._part_key(2, users), owner)
	var wire_slot := converter._pick(colors[2], source.materials[3], true, "", owner)
	check(body_slot == 9 and wire_slot == 49, "colours go to the nearest slot of their material (%d, %d)" % [body_slot, wire_slot])
	check(door_slot == 9 + 128, "a part that looks like the body gets the twin (%d)" % door_slot)
	check(converter._rewrite(path, {1: body_slot, 2: door_slot, 3: wire_slot}), "the file is rewritten")
	var bytes := FileAccess.get_file_as_bytes(path)
	check(bytes.decode_u32(16) == bytes.size() - 20, "and stays a valid .vox")
	check(bytes.slice(20 + 12 + 12 + 12 + 4, 20 + 12 + 12 + 12 + 4 + 16) == PackedByteArray([0, 0, 0, 9, 1, 0, 0, 9, 2, 0, 0, 137, 3, 0, 0, 49]),
			"with every voxel in its new slot")
	DirAccess.remove_absolute(path)


## A region becomes a part without changing how the model looks (the Voxel Prop panel's tool).
func _make_part() -> void:
	var cells := {}
	for x in 4:
		for y in 4:
			cells[Vector3i(x, y, 0)] = 9 if x < 3 else 10
	var model := _model(cells)
	var slots := VoxelRepaint.plan(model, Vector3i(0, 0, 0), Vector3i(3, 1, 0), [])
	check(slots == {9: 137, 10: 138}, "slots shared with the rest become twins %s" % slots)
	slots = VoxelRepaint.plan(model, Vector3i(3, 0, 0), Vector3i(3, 3, 0), [])
	check(slots == {10: 10}, "a slot only the region uses stays")
	var problem: Array[String] = []
	check(VoxelRepaint.plan(model, Vector3i(8, 8, 8), Vector3i(9, 9, 9), [], problem).is_empty() and problem.size() == 1,
			"an empty region is refused")


## The door check: an overlay door swings clear, one set into its frame cuts into it.
func _swing() -> void:
	var overlay := VoxelGrid.new(Vector3i(20, 20, 12))
	var inset := VoxelGrid.new(Vector3i(20, 20, 12))
	for x in 20:
		for y in 20:
			for z in 8:
				overlay.set_cell(Vector3i(x, y, z), 9)
				inset.set_cell(Vector3i(x, y, z), 9)
			var door := x >= 3 and x <= 16 and y >= 3 and y <= 16
			if door:
				overlay.set_cell(Vector3i(x, y, 8), 137)
			for z in range(8, 12):
				inset.set_cell(Vector3i(x, y, z), 137 if door else 9)
	var axis := Vector3.DOWN
	check(VoxelSwing.check(overlay, [137], Vector3(3, 0, 9), axis, 95.0).angle < 0.0, "a door over the front swings clear")
	var cut := VoxelSwing.check(inset, [137], Vector3(3, 0, 8), axis, 95.0)
	check(cut.angle > 0.0, "one set deep into its frame doesn't (from %.0f degrees)" % cut.angle)


func _lights() -> void:
	var preset := ScrapPreset.new()
	var source := VoxelModelSource.new()
	var cells := {}
	for x in 40:
		for y in 10:
			for z in 10:
				cells[Vector3i(x, y, z)] = 97 if y == 9 else 38
	source.model = _model(cells)
	preset.source = source
	var body := preset.spawn(level, Transform3D(Basis.IDENTITY, Vector3(13.0, 0.02, -12.0)))
	await frames(5)
	check(body.colors.has_glow and _glow(body) > 0.0, "light slots glow")
	body.set_lit(false)
	check(_glow(body) == 0.0, "and go dark when switched off")
	body.set_lit(true)
	check(_glow(body) > 0.0, "and on again")
	var pieces: Array[VoxelBody] = []
	body.piece_detached.connect(func(piece: VoxelBody) -> void: pieces.append(piece))
	for y in 10:
		for z in 10:
			body.carve_sphere(body.to_global(Vector3(12.5, y + 0.5, z + 0.5) * 0.02), 0.022)
	await frames(20)
	check(pieces.size() == 1 and _glow(pieces[0]) == 0.0 and _glow(body) > 0.0, "a piece cut loose goes dark")
	for thing in bodies():
		if thing.preset == preset:
			thing.queue_free()
	var generator := level.find_children("*", "PowerSource", true, false).front() as PowerSource
	for node in level.find_children("*", "PowerSwitch", true, false):
		(node as PowerSwitch).on = true
	var cycle := DayNightCycle.find(get_tree())
	cycle.running = false
	cycle.time_of_day = 0.5
	cycle.apply()
	await frames(20)
	var lamp: VoxelBody
	for thing in bodies():
		if thing.preset != null and thing.preset.resource_path.ends_with("lamp_post.tres"):
			lamp = thing
	check(lamp != null and lamp.colors.has_glow and _glow(lamp) > 0.0, "the yard lamp's bulb shines at night")
	generator.running = false
	await frames(30)
	check(_glow(lamp) == 0.0, "and goes out with the generator")
	generator.running = true
	await frames(20)


## What the body's meshes glow with now: the lit material's strength, 0 when dark.
func _glow(body: VoxelBody) -> float:
	var most := 0.0
	for instance in body.get_mesh_instances():
		var material := instance.material_override as ShaderMaterial
		if material == null and instance.mesh != null:
			material = instance.mesh.surface_get_material(0) as ShaderMaterial
		if material != null:
			most = maxf(most, float(material.get_shader_parameter(&"palette_glow")))
	return most


func _panel_model(body_slot: int, panel_slot: int) -> VoxelModelSource:
	var cells := {}
	for x in 24:
		for y in 24:
			for z in 8:
				cells[Vector3i(x, y, z)] = body_slot
			if x > 3 and x < 20 and y > 3 and y < 20:
				cells[Vector3i(x, y, 8)] = panel_slot
	var source := VoxelModelSource.new()
	source.model = _model(cells)
	return source


## Share of the open voxels that aren't their painted colour (give or take shading) any more.
func _changed(style: VoxelWeathering, source: VoxelModelSource) -> float:
	var grid := source.build_grid()
	var palette := source.get_palette()
	var result := style.weather(grid, palette, 5, source.get_slot_info())
	var changed := 0
	var total := 0
	for i in grid.cells.size():
		if grid.cells[i] == VoxelGrid.EMPTY:
			continue
		total += 1
		var a := palette[grid.cells[i]]
		var b := result.palette[result.grid.cells[i]]
		if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.15:
			changed += 1
	return float(changed) / total


## Share of voxels in a colour of the style's rust.
func _rust(style: VoxelWeathering, source: VoxelModelSource) -> float:
	var grid := source.build_grid()
	var result := style.weather(grid, source.get_palette(), 5, source.get_slot_info())
	var rust := {}
	for shade in 8:
		rust[VoxelWeathering._default_rust().sample(shade / 7.0).to_html()] = true
	var count := 0
	var total := 0
	for i in grid.cells.size():
		if grid.cells[i] == VoxelGrid.EMPTY:
			continue
		total += 1
		if rust.has(result.palette[result.grid.cells[i]].to_html()):
			count += 1
	return float(count) / total


func _model(cells: Dictionary) -> VoxelModelData:
	var model := VoxelModelData.new()
	model.palette = VoxelPalette.get_project().colors.duplicate()
	var bytes := PackedByteArray()
	var hi := Vector3i.ZERO
	for p: Vector3i in cells:
		bytes.append_array([p.x, p.y, p.z, cells[p]])
		hi = hi.max(p)
	model.voxels = bytes
	model.size = hi + Vector3i.ONE
	return model


func _write_vox(path: String, voxels: Array, colors: Array[Color]) -> void:
	var body := PackedByteArray()
	body.append_array("SIZE".to_ascii_buffer())
	body.append_array(PackedInt32Array([12, 0, 4, 1, 1]).to_byte_array())
	body.append_array("XYZI".to_ascii_buffer())
	body.append_array(PackedInt32Array([4 + voxels.size() * 4, 0, voxels.size()]).to_byte_array())
	for v: Vector4i in voxels:
		body.append_array([v.x, v.y, v.z, v.w])
	body.append_array("RGBA".to_ascii_buffer())
	body.append_array(PackedInt32Array([1024, 0]).to_byte_array())
	var rgba := PackedByteArray()
	rgba.resize(1024)
	for i in colors.size():
		rgba[i * 4] = colors[i].r8
		rgba[i * 4 + 1] = colors[i].g8
		rgba[i * 4 + 2] = colors[i].b8
		rgba[i * 4 + 3] = 255
	body.append_array(rgba)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer("VOX ".to_ascii_buffer())
	file.store_32(150)
	file.store_buffer("MAIN".to_ascii_buffer())
	file.store_32(0)
	file.store_32(body.size())
	file.store_buffer(body)
