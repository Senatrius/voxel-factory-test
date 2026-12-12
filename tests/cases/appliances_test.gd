extends TestCase
## The appliances batch: PC case, CRT TV, gas stove, fridge and car battery. Each spawns whole
## with its parts and materials; every salvageable part, cut free on its own, is worth its price;
## doors open; the oven and fridge hold things on their shelves; and each hazard does its thing
## when breached: the picture tube implodes, the stove's gas line flares without throwing the
## stove, the battery leaks acid that eats into what it touches.

const SPOT := Vector3(13.0, 0.02, -12.0)


func run() -> void:
	await load_level()
	await frames(10)
	await check_prop("pc_case", ["Power supply", "Motherboard", "RAM stick", "Hard drive"], ["Copper", "Aluminium"], 1)
	await check_prop("crt_tv", ["Vacuum tube", "Vacuum tube", "Vacuum tube"], ["Copper", "Glass", "Wood"], 0)
	await check_prop("gas_stove", ["Gas valve"], ["Brass", "Copper"], 1)
	await check_prop("fridge", ["Compressor", "Condenser coil", "Thermostat"], ["Copper"], 1)
	await check_prop("car_battery", ["Car battery"], ["Lead"], 0)
	await shelves("gas_stove")
	await shelves("fridge")
	await implosion()
	await gas_flare()
	await acid()


func spawn_prop(name: String, at := SPOT) -> VoxelBody:
	for body in bodies():
		if body.global_position.distance_to(at) < 3.0:
			body.queue_free()
	await frames(2)
	var body := spawn("res://data/props/%s.tres" % name, at)
	await frames(20)
	return body


func material_count(body: VoxelBody, display_name: String) -> int:
	for slot in body.tags.materials.size():
		var material := body.tags.materials[slot]
		if material != null and material.display_name == display_name:
			return body.get_material_count(slot)
	return 0


func check_prop(name: String, part_names: Array, material_names: Array, doors: int) -> void:
	var body := await spawn_prop(name)
	var found := Appraisal.parts(body).map(func(condition: Appraisal.PartCondition) -> String: return condition.part.display_name)
	found.sort()
	part_names.sort()
	note("%s: %d voxels, %.1f kg, parts %s" % [body.get_display_name(), body.solid_count, body.mass, found])
	check(found == part_names, "%s holds its parts" % body.get_display_name())
	check(material_names.all(func(m: String) -> bool: return material_count(body, m) > 0),
			"%s is partly %s" % [body.get_display_name(), ", ".join(material_names)])
	var hinges := body.find_children("*", "HingedDoor", false, false)
	check(hinges.size() == doors, "%s has %d door(s)" % [body.get_display_name(), doors])
	for hinge: HingedDoor in hinges:
		hinge.open()
	await frames(90)
	check(hinges.all(func(hinge: HingedDoor) -> bool: return hinge.get_angle() > deg_to_rad(60.0)),
			"%s's door opens" % body.get_display_name())

	# Every salvageable part, cut free on its own, sells for its price.
	var priced := []
	for slot in range(1, body.tags.parts.size()):
		var part := body.tags.parts[slot] as ScrapPart
		if part == null or body.get_part_count(slot) == 0:
			continue
		var cells := PackedInt32Array()
		var parts := body.grid.parts
		for i in parts.size():
			if parts[i] == slot and body.grid.cells[i] != VoxelGrid.EMPTY:
				cells.append(i)
		var piece := body.split_off(cells)
		priced.append([part.display_name, piece != null and is_equal_approx(Appraisal.salvage_value(piece), part.value)])
		if piece != null:
			piece.queue_free()
	note("  cut free: %s" % [priced])
	check(priced.all(func(entry: Array) -> bool: return entry[1]), "each of %s's parts sells once cut free" % body.get_display_name())
	body.queue_free()
	await frames(2)


## With the table forced to always roll something, things land on the shelves inside.
func shelves(name: String) -> void:
	var preset: ScrapPreset = load("res://data/props/%s.tres" % name)
	var feature: ContentsFeature = null
	for f in preset.features:
		if f is ContentsFeature:
			feature = f
	var table := feature.table
	feature.table = table.duplicate()
	feature.table.empty_chance = 0.0
	var body := await spawn_prop(name)
	feature.table = table
	await frames(30)
	var box := AABB(body.global_position, Vector3.ZERO)
	box = body.global_transform * AABB(Vector3.ZERO, body.get_extent())
	var inside := bodies().filter(func(other: VoxelBody) -> bool:
		return other != body and other.preset != body.preset and box.has_point(other.global_transform * other.center_of_mass))
	note("%s holds %s" % [body.get_display_name(), inside.map(func(b: VoxelBody) -> String: return b.get_display_name())])
	check(inside.size() >= feature.levels.size() * feature.rolls / 2, "the %s's shelves hold things" % body.get_display_name())
	for other in inside:
		other.queue_free()
	body.queue_free()
	await frames(2)


func breach(body: VoxelBody, part_name: String, radius := 0.03) -> void:
	var slot := -1
	for s in body.tags.parts.size():
		if body.tags.parts[s] != null and body.tags.parts[s].display_name == part_name:
			slot = s
	var box: AABB = body.get_part_bounds()[slot]
	# The first part voxel, so the cut surely touches the part.
	var parts := body.grid.parts
	for i in parts.size():
		if parts[i] == slot and body.grid.cells[i] != VoxelGrid.EMPTY:
			body.carve_sphere(body.to_global((Vector3(body.grid.position_of(i)) + Vector3.ONE * 0.5) * body.voxel_size), radius)
			return


func implosion() -> void:
	var tv := await spawn_prop("crt_tv")
	var hazard := Hazard.find_on(tv)
	var glass := material_count(tv, "Glass")
	breach(tv, "Picture tube")
	await frames(10)
	note("picture tube: glass %d -> %d voxels" % [glass, material_count(tv, "Glass") if is_instance_valid(tv) else -1])
	check(hazard != null and hazard.spent, "cutting the picture tube makes it implode")
	if is_instance_valid(tv):
		tv.queue_free()
	await frames(5)


func gas_flare() -> void:
	var stove := await spawn_prop("gas_stove")
	var hazard := Hazard.find_on(stove) as GasTankHazard
	var start := stove.global_position
	breach(stove, "Gas line", 0.02)
	await frames(5)
	check(hazard != null and hazard.is_jetting(), "cutting the gas line lights a flare")
	await frames(60)
	note("stove moved %.2f m during the flare" % stove.global_position.distance_to(start))
	check(stove.global_position.distance_to(start) < 0.1, "the flare doesn't throw the stove around")
	await frames(60)
	check(hazard.spent and not hazard.is_jetting(), "and burns out")
	stove.queue_free()
	await frames(5)


func acid() -> void:
	var battery := await spawn_prop("car_battery")
	var victim := spawn("res://data/props/steel_plate.tres", SPOT + Vector3(0.0, 0.0, 0.2))
	await frames(20)
	var hazard := Hazard.find_on(battery)
	var battery_voxels := battery.solid_count
	var plate_voxels := victim.solid_count
	breach(battery, "Battery acid", 0.02)
	await frames(5)
	var puddles := level.find_children("*", "AcidPuddle", true, false)
	check(hazard.spent and puddles.size() == 1, "cutting into the acid makes it leak")
	await frames(240)
	note("acid ate %d voxels of the battery, %d of a plate next to it" % [battery_voxels - battery.solid_count - 1, plate_voxels - victim.solid_count])
	check(battery.solid_count < battery_voxels - 10, "the acid eats into the battery")
	battery.queue_free()
	victim.queue_free()
	await frames(5)
