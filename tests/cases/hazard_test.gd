extends TestCase
## Hazards: a fuel can blows when heated or cut, an ammo box cooks off in a string of pops, a gas
## cylinder warns and then blows its top off and scorches what is near, or turns into a rocket
## when cut open. Blasts set off other hazards nearby.

var _blasts := 0


func run() -> void:
	await load_level()
	get_tree().node_added.connect(_count_blast)
	await _fuel_can_heated()
	await _fuel_can_cut()
	await _ammo_box()
	await _gas_cylinder_heated()
	await _gas_cylinder_cut()


## Records whether a hazard warned and went off, without touching it after it is freed.
func _watch(hazard: Hazard) -> Dictionary:
	var state := {"warned": false, "went_off": false}
	hazard.warning_started.connect(func() -> void: state.warned = true)
	hazard.went_off.connect(func() -> void: state.went_off = true)
	hazard.tree_exiting.connect(func() -> void: state.went_off = true)
	return state


func _count_blast(node: Node) -> void:
	if node is Blast:
		_blasts += 1


func hazard_of(body: VoxelBody) -> Hazard:
	for child in body.get_children():
		if child is Hazard:
			return child
	return null


## Warms a body gently from the middle, like holding a torch near it, until `until` returns true
## or the time runs out. Returns the seconds it took.
func warm(body: VoxelBody, heat_per_frame: float, seconds: float, until: Callable) -> float:
	var frame := 0
	while frame < int(seconds * 60.0) and not until.call():
		if is_instance_valid(body) and not body.is_queued_for_deletion():
			var center := body.global_transform * (body.get_extent() * 0.5)
			body.apply_heat_sphere(center, 0.4, heat_per_frame)
		await frames(1)
		frame += 1
	return frame / 60.0


func _fuel_can_heated() -> void:
	var can := spawn("res://data/props/fuel_can.tres", Vector3(-7.0, 0.02, -1.0))
	var tin := spawn("res://data/props/tin_can.tres", Vector3(-6.4, 0.02, -1.0))
	await frames(10)
	var hazard := hazard_of(can)
	check(hazard != null, "a fuel can carries a hazard")
	var state := _watch(hazard)
	var before := can.solid_count
	var tin_start := tin.global_position
	var took := await warm(can, 0.003, 10.0, func() -> bool: return state.went_off)
	note("fuel can went off after %.1f s of warming" % took)
	check(state.warned, "it warns before it blows")
	check(took < 10.0, "heat sets it off")
	await frames(20)
	var left := can.solid_count if is_instance_valid(can) else 0
	check(left < before * 0.8, "the blast tears the can apart (%d of %d voxels left)" % [left, before])
	var thrown := not is_instance_valid(tin) or tin.global_position.distance_to(tin_start) > 0.3
	check(thrown, "the blast throws a tin can next to it")


func _fuel_can_cut() -> void:
	var can := spawn("res://data/props/fuel_can.tres", Vector3(-7.0, 0.02, 1.5))
	await frames(10)
	var hazard := hazard_of(can)
	var blasts := _blasts
	can.carve_sphere(can.global_transform * (can.get_extent() * Vector3(0.5, 0.5, 1.0)), 0.03)
	await frames(30)
	check(hazard.spent and _blasts > blasts, "cutting into a fuel can sets it off")


func _ammo_box() -> void:
	var box := spawn("res://data/props/ammo_box.tres", Vector3(-9.0, 0.02, -1.0))
	await frames(10)
	var hazard := hazard_of(box)
	var blasts := _blasts
	var state := _watch(hazard)
	await warm(box, 0.003, 10.0, func() -> bool: return state.went_off)
	await frames(6 * 60)
	var pops := _blasts - blasts
	note("ammo box cooked off with %d pops" % pops)
	check(pops >= 10, "the ammo box cooks off in a string of pops")


func _gas_cylinder_heated() -> void:
	var cylinder := spawn("res://data/props/gas_cylinder.tres", Vector3(-8.0, 0.02, 4.0))
	var can := spawn("res://data/props/fuel_can.tres", Vector3(-7.0, 0.02, 4.2))
	# Something big and fixed nearby to scorch (the generator is indestructible now).
	var washer_preset: VoxelBodyPreset = load("res://data/props/washing_machine.tres")
	var washer := washer_preset.create_body()
	washer.anchored = true
	washer_preset.place(washer, level, Transform3D(Basis.IDENTITY, Vector3(-8.0, 0.0, 5.4)))
	await frames(10)
	var hazard := hazard_of(cylinder) as GasTankHazard
	var can_hazard := hazard_of(can)
	var tags := cylinder.tags
	var top_before := cylinder.global_position.y + cylinder.get_extent().y
	var state := _watch(hazard)
	var took := await warm(cylinder, 0.006, 15.0, func() -> bool: return state.went_off)
	note("gas cylinder went off after %.1f s of warming" % took)
	check(state.warned, "the cylinder warns (vents and shudders) first")
	check(hazard.spent and not hazard.is_jetting(), "heat makes it blow")
	var worst := 0.0
	var highest := 0.0
	var biggest_piece := 0
	for i in 40:
		var t := Time.get_ticks_usec()
		await frames(1)
		worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
		for body in bodies():
			if body.tags == tags and body != cylinder:
				biggest_piece = maxi(biggest_piece, body.solid_count)
				if body.solid_count > 200:
					highest = maxf(highest, body.global_position.y)
	note("worst frame after the blast %.1f ms; biggest piece %d voxels, up to %.2f m (top was %.2f m)" % [
			worst, biggest_piece, highest, top_before])
	check(highest > top_before, "the top is blown off and up in one piece")
	check(can_hazard.spent, "the fuel can next to it goes off too")
	check(washer.heat.is_hot(), "the washing machine nearby is scorched")


func _gas_cylinder_cut() -> void:
	var cylinder := spawn("res://data/props/gas_cylinder.tres", Vector3(-10.0, 0.02, 1.0))
	await frames(10)
	var hazard := hazard_of(cylinder) as GasTankHazard
	var side := cylinder.to_global(Vector3(10.5, 30.5, 19.5) * cylinder.voxel_size)
	cylinder.carve_sphere(side, 0.03)
	await frames(5)
	check(hazard.is_jetting(), "cutting the cylinder open starts a gas jet")
	var fastest := 0.0
	for i in 60:
		await frames(1)
		if is_instance_valid(cylinder):
			fastest = maxf(fastest, cylinder.linear_velocity.length())
	note("the jet pushed the cylinder to %.1f m/s" % fastest)
	check(fastest > 2.0, "the jet pushes the cylinder like a rocket")
	await frames(int(hazard.jet_duration * 60.0))
	check(not hazard.is_jetting() and hazard.spent, "the jet burns out")
