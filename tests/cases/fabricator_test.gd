extends TestCase
## The fabricator in the yard: its console lists the wide nozzle at one slag per voxel; choosing
## it (a real click) shows the ghost; Build takes one slag per voxel as it goes, pauses without
## slag or power and resumes; the rate follows seconds_per_voxel; Cancel refunds; the finished
## nozzle can't be bumped into but is taken with E, which unlocks the tip, and can't be built
## again.

var player: Player
var fabricator: Fabricator
var terminal: FabricatorTerminal
var screen: WorldScreen
var nozzle: Blueprint = load("res://data/blueprints/wide_nozzle.tres")


func run() -> void:
	await load_level()
	Unlocks.reset()
	Slag.spend(Slag.amount)
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	fabricator = get_tree().get_first_node_in_group(Fabricator.GROUP) as Fabricator
	var found := level.find_children("*", "FabricatorTerminal", true, false)
	terminal = found.front() as FabricatorTerminal if not found.is_empty() else null
	check(fabricator != null and terminal != null, "the yard has a fabricator and its console")
	if fabricator == null or terminal == null:
		return
	screen = WorldScreen.of(terminal)
	await frames(30)
	check(fabricator.powered and screen.powered, "both run on the yard's power")
	await _choose()
	await _pay_as_you_go()
	await _power_and_rate()
	await _cancel()
	await _finish_and_take()
	Unlocks.reset()
	Slag.spend(Slag.amount)


func _choose() -> void:
	var model: VoxelModelData = load("res://assets/voxels/props/wide_nozzle.vox")
	check(nozzle.get_slag_cost() == model.get_voxel_count() and nozzle.get_slag_cost() > 0,
			"the nozzle costs one slag per voxel (%d)" % nozzle.get_slag_cost())
	var row := terminal.get_blueprint_button(nozzle)
	check(row != null and row.text.contains("%d slag" % nozzle.get_slag_cost()), "the console lists it with its cost")
	check(fabricator.state == Fabricator.State.IDLE, "nothing is chosen at first")
	await stand_at_screen(player, screen, 0.7)
	await click_on_screen(player, screen, row)
	await frames(8)
	check(fabricator.get_blueprint() == nozzle and fabricator.state == Fabricator.State.PREVIEW,
			"clicking it chooses it")
	var ghost := fabricator.get_node("Ghost") as MultiMeshInstance3D
	check(ghost.multimesh != null and ghost.multimesh.instance_count == nozzle.get_slag_cost(),
			"its ghost is on the table, a cube per voxel")
	check(terminal.get_cost_text().contains("%d slag" % nozzle.get_slag_cost()), "the console shows the cost")


func _pay_as_you_go() -> void:
	fabricator.seconds_per_voxel = 0.01
	await click_on_screen(player, screen, terminal.get_build_button())
	await frames(10)
	check(fabricator.state == Fabricator.State.BUILDING, "Build starts it")
	check(fabricator.get_built_count() == 0 and fabricator.is_waiting_for_slag(), "with no slag it waits")
	check(terminal.get_status_text().contains("slag"), "and says it needs slag")
	Slag.add(40)
	await frames(30)
	check(fabricator.get_built_count() == 40 and Slag.amount == 0, "40 slag builds 40 voxels")
	check(fabricator.is_waiting_for_slag(), "then it waits again")
	var voxels := fabricator.get_node("Voxels") as MultiMeshInstance3D
	check(voxels.multimesh.visible_instance_count == 40, "40 voxels are drawn")


func _power_and_rate() -> void:
	var generator := level.find_children("*", "PowerSource", true, false).front() as PowerSource
	generator.running = false
	await frames(30)
	Slag.add(100)
	var before := fabricator.get_built_count()
	await frames(30)
	check(not fabricator.powered and fabricator.get_built_count() == before, "without power it doesn't build")
	check(Slag.amount == 100, "nor take slag")
	generator.running = true
	await frames(30)
	check(fabricator.powered and fabricator.get_built_count() > before, "with power back it carries on")
	fabricator.seconds_per_voxel = 0.05
	await frames(2)
	var start := fabricator.get_built_count()
	await frames(60)
	var rate := fabricator.get_built_count() - start
	note("%d voxels in 1 s at 0.05 s per voxel" % rate)
	check(rate >= 18 and rate <= 22, "it builds a voxel every seconds_per_voxel")


func _cancel() -> void:
	var spent := fabricator.get_spent()
	var slag := Slag.amount
	await stand_at_screen(player, screen, 0.7)
	await click_on_screen(player, screen, terminal.get_cancel_button())
	await frames(4)
	check(fabricator.state == Fabricator.State.PREVIEW and fabricator.get_built_count() == 0, "Cancel stops the build")
	check(Slag.amount == slag + spent, "and refunds the %d slag spent" % spent)


func _finish_and_take() -> void:
	fabricator.seconds_per_voxel = 0.002
	Slag.add(nozzle.get_slag_cost())
	fabricator.start()
	for frame in 300:
		if fabricator.state == Fabricator.State.DONE:
			break
		await frames(1)
	check(fabricator.state == Fabricator.State.DONE, "it finishes")
	check(terminal.get_status_text() != "" and fabricator.get_status().contains("take"), "and asks to take it")
	# Nothing collides with it: a can dropped on it lands on the plate through it.
	var item_top := fabricator.get_item_center().y + nozzle.get_extent().y * 0.5
	var can := spawn("res://data/props/tin_can.tres", fabricator.get_item_center() + Vector3(0, 0.25, 0))
	await frames(90)
	var lowest := INF
	for corner in 8:
		var local := Vector3(corner & 1, (corner >> 1) & 1, (corner >> 2) & 1) * can.get_extent()
		lowest = minf(lowest, (can.global_transform * local).y)
	note("item top %.3f, can's lowest point %.3f (plate %.3f)" % [item_top, lowest, fabricator.global_position.y])
	check(lowest < item_top - 0.02 and absf(lowest - fabricator.global_position.y) < 0.02,
			"it has no collision: a can falls through it onto the plate")
	can.queue_free()
	await frames(2)
	# Take it with E.
	player.global_position = fabricator.global_position + fabricator.global_basis.z * 0.75 - Vector3(0, fabricator.global_position.y - 0.05, 0)
	player.rotation = Vector3.ZERO
	await frames(2)
	player.head.look_at(fabricator.get_item_center())
	await frames(3)
	var prompt := player.interact.get_prompt()
	check(prompt.contains("Take Wide nozzle"), "looking at it offers \"%s\"" % prompt)
	await tap(InputActions.INTERACT)
	await frames(2)
	check(Unlocks.has(UnlockId.WIDE_NOZZLE), "taking it unlocks the wide nozzle")
	check(fabricator.state == Fabricator.State.IDLE and fabricator.get_node("Voxels").multimesh == null, "and clears the table")
	check(player.torch.get_available_tips().size() == 2, "the torch now has two tips")
	check(not nozzle.is_available(), "it can't be built again")
	fabricator.select(nozzle)
	check(not fabricator.start() and fabricator.get_status() == "Already made.",
			"choosing it again shows it's made and Build does nothing")
	await frames(8)
	var row := terminal.get_blueprint_button(nozzle)
	check(row != null and row.text.contains("owned"), "the console lists it as owned")
	fabricator.select(null)
