extends TestCase
## Saving: a level cut up, looted and switched about comes back as it was left, nothing that
## was used up returns, and a damaged or newer save file is handled.

const PATH := "user://test_saves/test.dat"
const YARD := "res://tests/levels/test_yard.tscn"
const WASHING_MACHINE := "res://data/props/washing_machine.tres"


func run() -> void:
	_test_delta()
	_test_file()
	await _test_yard()


func _test_delta() -> void:
	var preset := load(WASHING_MACHINE) as VoxelBodyPreset
	var original := preset.get_template(0)
	var full := original.grid
	check(VoxelDelta.encode(full.cells, full.size, Vector3i.ZERO, full.cells, full.size).is_empty(),
			"nothing is stored for an uncut body")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var exact := true
	for trial in 6:
		var lo := Vector3i.ZERO
		var size := full.size
		if trial > 0:
			lo = Vector3i(rng.randi_range(0, full.size.x / 2), rng.randi_range(0, full.size.y / 2), rng.randi_range(0, full.size.z / 2))
			size = Vector3i(rng.randi_range(1, full.size.x - lo.x), rng.randi_range(1, full.size.y - lo.y), rng.randi_range(1, full.size.z - lo.z))
		var cut := VoxelDelta.decode(PackedInt32Array(), size, lo, full)
		var cells := cut.cells
		for ball in 5:
			var center := Vector3(rng.randf() * size.x, rng.randf() * size.y, rng.randf() * size.z)
			for i in cells.size():
				if center.distance_to(Vector3(cut.position_of(i))) < 5.0:
					cells[i] = VoxelGrid.EMPTY
		var runs := VoxelDelta.encode(cells, size, lo, full.cells, full.size)
		var back := VoxelDelta.decode(runs, size, lo, full)
		exact = exact and back != null and back.cells == cells
	check(exact, "cut bodies and pieces decode to exactly what was encoded")
	check(VoxelDelta.decode(PackedInt32Array(), full.size, Vector3i.ONE, full) == null
			and VoxelDelta.decode(PackedInt32Array([0, 1 << 30]), full.size, Vector3i.ZERO, full) == null,
			"a delta that doesn't fit is refused")


func _test_file() -> void:
	_clean()
	var file := SaveFile.new(PATH)
	var out := {}
	check(file.read(out) == SaveFile.Result.MISSING, "no file: a new game")
	check(file.write({"n": 1}) == OK and file.write({"n": 2}) == OK, "saves are written")
	check(file.read(out) == SaveFile.Result.OK and out.n == 2, "the latest is read back")
	_damage(PATH)
	check(file.read(out) == SaveFile.Result.OK and out.n == 1, "a damaged file falls back to the backup")
	file.write({"n": 3})
	_damage(PATH)
	check(file.read(out) == SaveFile.Result.OK and out.n == 1, "a damaged file never replaces the backup")
	_damage(file.get_backup_path())
	check(file.read(out) == SaveFile.Result.DAMAGED, "both damaged is reported")
	file.write({"n": 4})
	var raw := FileAccess.open(PATH, FileAccess.READ_WRITE)
	raw.seek(4)
	raw.store_32(SaveFile.VERSION + 1)
	raw.close()
	check(file.read(out) == SaveFile.Result.TOO_NEW, "a newer version's file is recognised")
	file.set_aside()
	check(not file.exists() and FileAccess.file_exists(PATH + ".old"), "a new game keeps the old file aside")
	_clean()


func _test_yard() -> void:
	SaveGame.load_progress({})
	await _open_yard({})
	# The field spawns one a frame; let it all come to rest.
	await frames(150)

	# Progress.
	Wallet.earn(123.0)
	Slag.add(5000)
	Upgrades.set_level(UpgradeId.SCRAP_PRICE, 2)
	Unlocks.grant(UnlockId.WIDE_NOZZLE)
	var money := Wallet.money

	# Cut the washing machine in two, and a hole in what is left.
	var washer := level.get_node("Showcase/WashingMachine") as VoxelBody
	var washer_count := washer.solid_count
	_slice(washer, 0.6)
	await frames(30)
	washer.carve_sphere(washer.to_global(washer.get_extent() * Vector3(0.5, 0.3, 1.0)), 0.1)
	# Gone for good.
	level.get_node("Showcase/AcUnit").queue_free()
	var field := level.get_node("JunkField") as JunkField
	for i in 10:
		field._spawned[i].queue_free()
	field.process_mode = Node.PROCESS_MODE_DISABLED
	# Doors: the locker's stands open; its contents differ from any other's.
	var locker := level.get_node("Showcase/Locker") as VoxelBody
	var hinge := _hinge_of(locker)
	hinge.open()
	var fridge := level.get_node("ShowcaseAppliances/Fridge") as VoxelBody
	var fridge_contents := fridge.get_node("Contents") as ContainerContents
	# A half-built nozzle (while there is power), and a drone at work.
	var fabricator := get_fabricator()
	fabricator.seconds_per_voxel = 0.01
	Tickets.learn(fabricator.blueprints[1])
	Tickets.pick_up(fabricator.blueprints[2])
	fabricator.select(fabricator.blueprints[1])
	fabricator.start()
	Fabricator.deploy(load("res://data/blueprints/hauler_drone.tres"), level, Transform3D(Basis.IDENTITY, Vector3(0, 2, 0)))
	await frames(90)
	fabricator.seconds_per_voxel = 1000.0
	# Devices, a cable, the clock.
	var source := level.find_children("*", "PowerSource", true, false)[0] as PowerSource
	source.running = false
	var wire := level.get_node("Power/CableSwitchLamp") as Wire
	var run_body := _longest(wire)
	run_body.carve_sphere(run_body.global_transform * (run_body.get_extent() * 0.5), 0.04)
	var cycle := level.get_node("DayNightCycle") as DayNightCycle
	cycle.running = false
	cycle.time_of_day = 0.4
	# A hazard used up.
	var can := Hazard.find_on(level.get_node("Hazards/FuelCanA"))
	can.spent = true
	await frames(60)
	var player := level.get_node("Player") as Player
	player.global_position = Vector3(-2.0, 0.05, 6.0)
	player.rotation.y = 1.2
	await frames(60)
	for drone in get_tree().get_nodes_in_group(HaulerDrone.GROUP):
		drone.process_mode = Node.PROCESS_MODE_DISABLED
	await frames(2)

	var before := _describe()
	var things := fridge_contents.get_item_count()
	var door_angle := hinge.get_angle()
	var built := fabricator.get_built_count()
	check(door_angle > 0.5, "(the locker stands open)")
	check(built > 0 and fabricator.state == Fabricator.State.BUILDING, "(something is half-built)")
	check(not wire.conducts(), "(the cable is cut)")

	var t0 := Time.get_ticks_usec()
	var loot := _describe_contents()
	var sockets := _sockets()
	var world := WorldSave.capture(level)
	var t1 := Time.get_ticks_usec()
	world.finish()
	var t2 := Time.get_ticks_usec()
	var file := SaveFile.new(PATH)
	check(file.write({"progress": SaveGame.save_progress(), "world": world.data}) == OK, "the yard is written")
	var t3 := Time.get_ticks_usec()
	note("collect %.1f ms, work out %.1f ms, write %.1f ms, %d bodies, %.1f KB" % [(t1 - t0) / 1000.0,
			(t2 - t1) / 1000.0, (t3 - t2) / 1000.0, world.data.bodies.size(),
			FileAccess.open(PATH, FileAccess.READ).get_length() / 1024.0])

	level.free()
	level = null
	SaveGame.load_progress({})
	check(Wallet.money == 0.0 and Slag.amount == 0 and Unlocks.get_owned().is_empty(), "a new game starts empty")
	await frames(2)
	var saved := {}
	check(file.read(saved) == SaveFile.Result.OK, "and read back")
	SaveGame.load_progress(saved.progress)
	var t4 := Time.get_ticks_usec()
	await _open_yard(saved.world, 0)
	note("level loaded and restored in %.0f ms" % ((Time.get_ticks_usec() - t4) / 1000.0))
	check(is_equal_approx(Wallet.money, money) and Upgrades.get_level(UpgradeId.SCRAP_PRICE) == 2
			and Unlocks.has(UnlockId.WIDE_NOZZLE), "money, upgrades and unlocks are back")
	check(Tickets.is_known(load("res://data/blueprints/hauler_drone.tres")) and Tickets.get_carried().size() == 1, "tickets too")

	var after := _describe()
	var lost := before.filter(func(line: String) -> bool: return not after.has(line))
	var extra := after.filter(func(line: String) -> bool: return not before.has(line))
	for line: String in lost.slice(0, 8):
		note("lost   " + line)
	for line: String in extra.slice(0, 8):
		note("extra  " + line)
	check(lost.is_empty() and extra.is_empty(), "every body is back: same look, same voxels, same place (%d)" % before.size())
	check(_describe_contents() == loot, "containers hold exactly the same things: loading doesn't reroll loot (%d)" % loot.size())
	check(_sockets() == sockets, "the same parts can be pulled out (%d)" % sockets.size())
	check(inconsistent_bodies() == 0, "restored bodies' counts add up")
	check(level.get_node_or_null("Showcase/AcUnit") == null, "what was melted stays gone")
	washer = level.get_node("Showcase/WashingMachine") as VoxelBody
	check(washer != null and washer.solid_count < washer_count and washer.get_child_count() > 0, "the cut machine is still cut")
	check(level.find_children("*", "VoxelSpawner", true, false).is_empty(), "no spawner is left waiting")

	locker = level.get_node("Showcase/Locker") as VoxelBody
	hinge = _hinge_of(locker)
	check(hinge != null and absf(hinge.get_angle() - door_angle) < 0.05, "the door stands open as it did")
	var door_at := hinge.door.global_position
	await frames(60)
	check(hinge.is_attached() and hinge.get_hinge_error() < 0.02 and hinge.door.global_position.distance_to(door_at) < 0.25,
			"and still hangs on its hinge")
	hinge.close()
	await frames(150)
	check(not hinge.is_open(), "and closes")
	hinge.open()
	await frames(90)
	check(hinge.get_angle() > 1.0, "and opens again (%.2f)" % hinge.get_angle())

	fridge = level.get_node("ShowcaseAppliances/Fridge") as VoxelBody
	check((fridge.get_node("Contents") as ContainerContents).get_item_count() == things, "the fridge holds what it held (%d)" % things)
	check(not (level.find_children("*", "PowerSource", true, false)[0] as PowerSource).running, "the generator is still off")
	check(not (level.get_node("Power/CableSwitchLamp") as Wire).conducts(), "the cable is still cut")
	check((level.get_node("Terminals/CableGeneratorJunction") as Wire).conducts(), "the others are whole")
	check(absf((level.get_node("DayNightCycle") as DayNightCycle).time_of_day - 0.4) < 0.01, "it is the same time of day")
	check((_hazard_of(level.get_node("Hazards/FuelCanA"))).spent, "a used-up hazard stays used up")
	fabricator = level.find_children("*", "Fabricator", true, false)[0] as Fabricator
	check(fabricator.state == Fabricator.State.BUILDING and absi(fabricator.get_built_count() - built) < 30,
			"the half-built item is on the plate (%d)" % fabricator.get_built_count())
	check(get_tree().get_nodes_in_group(HaulerDrone.GROUP).size() == 1, "the drone is back")
	player = level.get_node("Player") as Player
	check(Vector2(player.global_position.x + 2.0, player.global_position.z - 6.0).length() < 0.2
			and is_equal_approx(player.rotation.y, 1.2), "the player stands where they stood")
	field = level.get_node("JunkField") as JunkField
	check(field._spawned.size() < field.target_count and field._initial_left == 0, "a cleared field is not restocked at once (%d)" % field._spawned.size())

	# A level that got something new since the save still spawns it.
	level.free()
	level = null
	await frames(2)
	(saved.world.spawners as Array).erase(^"Showcase/OilDrum")
	saved.world.bodies = (saved.world.bodies as Array).filter(func(r: Dictionary) -> bool: return r.get("spawner", ^"") != ^"Showcase/OilDrum")
	await _open_yard(saved.world)
	check(level.get_node_or_null("Showcase/OilDrum") is VoxelBody, "a prop added to the level after the save appears")

	# Saved in the frame something is cut through: it still comes apart after loading.
	var drum := level.get_node("Showcase/ChemicalDrum") as VoxelBody
	var whole := drum.solid_count
	drum.begin_edits()
	_slice(drum, 0.5)
	var torn := WorldSave.capture(level)
	torn.finish()
	drum.end_edits()
	level.free()
	level = null
	await frames(2)
	await _open_yard(torn.data, 90)
	drum = level.get_node("Showcase/ChemicalDrum") as VoxelBody
	check(drum.solid_count < whole * 0.8, "a cut finished after loading comes apart (%d of %d left)" % [drum.solid_count, whole])
	SaveGame.load_progress({})
	_clean()


## The yard, as a save (or a new game) opens it.
func _open_yard(world: Dictionary, wait := 5) -> void:
	level = load(YARD).instantiate()
	add_child(level)
	WorldSave.note_spawners(level)
	if not world.is_empty():
		WorldSave.restore(level, world)
	await frames(wait)


## Cuts a body right through at a share of its height.
func _slice(body: VoxelBody, share: float) -> void:
	var y := int(body.grid.size.y * share)
	var cells := PackedInt32Array()
	for z in body.grid.size.z:
		for x in body.grid.size.x:
			cells.append(body.grid.index_of(Vector3i(x, y, z)))
	body.remove_cells(cells)


func _hinge_of(body: VoxelBody) -> HingedDoor:
	for child in body.get_children():
		if child is HingedDoor:
			return child
	return null


func _hazard_of(body: Node) -> Hazard:
	for child in body.get_children():
		if child is Hazard:
			return child
	return null


func _longest(wire: Wire) -> VoxelBody:
	var best: VoxelBody
	for body in wire.get_bodies():
		if best == null or body.solid_count > best.solid_count:
			best = body
	return best


## One line per body that is saved: what it is, its voxels and where it is. Things in
## containers are left out (they may be records).
func _describe() -> Array[String]:
	var out: Array[String] = []
	for body in bodies():
		if ContainerContents.is_attached(body) or WorldSave._is_crumb(body):
			continue
		var at := body.global_position.snappedf(0.05)
		out.append("%s %d %d %s" % [body.preset.display_name, body.solid_count, hash(body.grid.cells), at.abs()])
	out.sort()
	return out


## Every thing in every container: which, look, slot and place in it.
func _describe_contents() -> Array[String]:
	var out: Array[String] = []
	for node in get_tree().get_nodes_in_group(ContainerContents.GROUP):
		if not level.is_ancestor_of(node):
			continue
		var holder := node as ContainerContents
		var state := holder.save_state(SaveContext.new())
		for thing: Array in state.things:
			var at := (thing[3][0] as Vector3).snappedf(0.02).abs()
			out.append("%s %s %d %d %s" % [holder.body.name, thing[0], thing[1], thing[2], at])
		out.append("%s holds %d others" % [holder.body.name, state.held.size()])
	out.sort()
	return out


## Where parts can still be pulled out, per prop.
func _sockets() -> Array[String]:
	var out: Array[String] = []
	for node in level.find_children("*", "PullOutPart", true, false):
		var item := node as PullOutPart
		if item.is_available():
			out.append("%s %s %d" % [item.body.name, item.panel_part.display_name, item.cells.size()])
	out.sort()
	return out


func _damage(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	var at := file.get_length() - 3
	file.seek(at)
	var byte := file.get_8()
	file.seek(at)
	file.store_8(byte ^ 0xFF)
	file.close()


func _clean() -> void:
	for suffix: String in ["", ".bak", ".tmp", ".old"]:
		if FileAccess.file_exists(PATH + suffix):
			DirAccess.remove_absolute(PATH + suffix)
