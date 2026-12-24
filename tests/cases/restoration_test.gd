extends TestCase
## The fabricator is found wrecked: it does nothing until its four sections are rebuilt with
## slag, from its console or with E on the wreck; it waits for slag and for whoever stands in the
## way, survives a save half-way, and powers up by itself when it is whole.

var player: Player
var fabricator: Fabricator
var restoration: Restoration
var body: VoxelBody


func run() -> void:
	Unlocks.reset()
	Slag.load_state({})
	_open({})
	await frames(30)
	_find()
	check(restoration != null and not fabricator.is_operational(), "the fabricator starts as a wreck")
	if restoration == null:
		return
	_check_wreck()
	await _rebuild_first_section()
	await _in_the_way()
	await _save_half_way()
	await _finish()
	Slag.load_state({})


## The yard, as a save (or a new game) opens it.
func _open(world: Dictionary) -> void:
	level = load(DEFAULT_LEVEL).instantiate()
	add_child(level)
	level.get_node("JunkField").process_mode = Node.PROCESS_MODE_DISABLED
	WorldSave.note_spawners(level)
	if not world.is_empty():
		WorldSave.restore(level, world)


func _find() -> void:
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	fabricator = get_tree().get_first_node_in_group(Fabricator.GROUP) as Fabricator
	body = fabricator.body
	restoration = fabricator.get_restoration()


func _check_wreck() -> void:
	var whole := body.original.get_solid_count()
	note("%d of %d voxels left, costs %d slag" % [body.solid_count, whole, _total_cost()])
	check(body.solid_count > whole * 0.15 and body.solid_count < whole * 0.5, "most of it is missing")
	var assigned := 0
	for cells: PackedInt32Array in restoration.cells:
		assigned += cells.size()
	check(assigned == whole - body.solid_count, "every missing voxel belongs to exactly one section")
	check(bodies().filter(func(b: VoxelBody) -> bool: return b.preset == body.preset).size() == 1, "nothing fell off it")
	check(not fabricator.select(fabricator.blueprints[0]) and fabricator.state == Fabricator.State.IDLE, "it can't print")
	check(not body.is_lit() and fabricator.powered, "its lights are out though there is power")


func _rebuild_first_section() -> void:
	var terminal := level.find_children("*", "FabricatorTerminal", true, false).front() as FabricatorTerminal
	var screen := WorldScreen.of(terminal)
	await frames(10)
	check(terminal.get_build_button().text == "REBUILD" and terminal.get_cost_text().contains("150"),
			"the console shows what to rebuild and its price (%s)" % terminal.get_cost_text())
	await stand_at_screen(player, screen, 0.7)
	await click_on_screen(player, screen, terminal.get_build_button())
	await frames(30)
	check(restoration.running and restoration.get_progress(0) == 0.0, "started without slag it waits")
	check(terminal.get_status_text().contains("Waiting for slag"), "and says so")
	restoration.sections[0].seconds = 2.0
	Slag.add(37.5)
	var worst := 0.0
	for i in 90:
		await frames(1)
		worst = maxf(worst, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
	note("worst physics step while building: %.1f ms (a section in 2 s)" % (worst * 1000.0))
	check(Slag.amount < 1.0 and absf(restoration.get_progress(0) - 0.25) < 0.01,
			"a quarter of the price builds a quarter (%.3f)" % restoration.get_progress(0))
	check(inconsistent_bodies() == 0, "the counts add up")
	check(body.heat.is_hot(), "what was just built glows")
	Slag.add(600)
	for i in 300:
		await frames(1)
		if restoration.current == 1:
			break
	check(restoration.current == 1 and absf(Slag.amount - 487.5) < 0.01, "the whole section takes exactly its price")
	check(not restoration.running, "the next one waits to be started")
	restoration.sections[0].seconds = 12.0


## E on the wreck starts the next section; nothing is built into the player.
func _in_the_way() -> void:
	# Beside the stump of the left frame, facing it, then inside it.
	var spot := body.to_global(Vector3(11, 0, 82) * body.voxel_size)
	player.global_position = spot
	await frames(2)
	player.look_at(Vector3(body.to_global(Vector3(11, 0, 34) * body.voxel_size)))
	player.rotation = Vector3(0, player.rotation.y, 0)
	player.head.look_at(body.to_global(Vector3(11, 30, 66) * body.voxel_size))
	await frames(3)
	var prompt := player.interact.get_prompt()
	check(prompt.contains("Rebuild left frame"), "looking at the wreck offers \"%s\"" % prompt)
	await tap(InputActions.INTERACT)
	check(restoration.running, "E starts it")
	restoration.sections[1].seconds = 3.0
	await frames(60)
	check(restoration.get_progress(1) > 0.1, "and it builds with the player beside it")
	var can := spawn("res://data/props/tin_can.tres", body.to_global(Vector3(11, 80, 34) * body.voxel_size))
	can.freeze = true
	can.freeze = false
	player.global_position = body.to_global(Vector3(11, 58, 34) * body.voxel_size)
	await frames(20)
	var stopped := restoration.get_progress(1)
	check(restoration.get_status().contains("in the way"), "with the player in there it says so")
	await frames(30)
	check(restoration.get_progress(1) == stopped, "and waits")
	can.queue_free()
	player.global_position = spot
	await frames(40)
	check(restoration.get_progress(1) > stopped, "until they are out")


func _save_half_way() -> void:
	var progress := restoration.get_progress(1)
	var count := body.solid_count
	var slag := Slag.amount
	var world := WorldSave.capture(level)
	world.finish()
	level.free()
	_open(bytes_to_var(var_to_bytes(world.data)))
	_find()
	restoration.sections[1].seconds = 1000.0
	check(body.solid_count == count, "a half-built machine loads half-built")
	check(restoration.current == 1 and absf(restoration.get_progress(1) - progress) < 0.001 and restoration.running,
			"and goes on where it was")
	await frames(20)
	check(slag - Slag.amount < 5.0, "without charging twice")


func _finish() -> void:
	player.global_position = Vector3(5.0, 0.05, 1.0)
	restoration.finish_now()
	check(restoration.is_restored() and body.solid_count == body.original.get_solid_count(), "all sections in: it is whole")
	check(not fabricator.is_operational(), "it takes a moment to power up")
	for i in 1200:
		await frames(1)
		if fabricator.is_operational():
			break
	check(fabricator.is_operational() and body.is_lit(), "then it is ready, lights on")
	var gantry := fabricator.find_children("*", "VoxelMovingPart", true, false)
	check(gantry.size() == 3, "the gantry moves on its own now")
	check(fabricator.state == Fabricator.State.PREVIEW, "something to make is on the plate")
	var painted := body.to_global(Vector3(70, 80, 47) * body.voxel_size)
	check((fabricator.get_node("Bridge/Head/Tool") as Node3D).position.length() < 0.001
			and fabricator.to_global(fabricator.tool_rest).distance_to(painted) < 0.03, "and parks where it was painted")
	Slag.add(100)
	fabricator.start()
	await frames(150)
	check(fabricator.get_built_count() > 0, "it prints")
	# Saved whole, it comes back whole and ready.
	var world := WorldSave.capture(level)
	world.finish()
	level.free()
	_open(world.data)
	_find()
	check(fabricator.is_operational() and fabricator.state == Fabricator.State.BUILDING, "a restored one loads ready, print and all")
	check(fabricator.find_children("*", "VoxelMovingPart", true, false).size() == 3, "with its gantry")


func _total_cost() -> int:
	var total := 0
	for section in restoration.sections:
		total += section.cost
	return total
