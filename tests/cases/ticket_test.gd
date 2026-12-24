extends TestCase
## Blueprint tickets: hidden in the yard's containers once per game, pocketed with E, never lost,
## used up in the console's slot, which adds their blueprint. What is made from them stays: a
## scanner, a mode for it, and boosts on top of the bought upgrades.

const GAS: Blueprint = preload("res://data/blueprints/gas_mix.tres")
const TANK: Blueprint = preload("res://data/blueprints/large_gas_tank.tres")
const SCANNER: Blueprint = preload("res://data/blueprints/scanner.tres")
const CABLES: Blueprint = preload("res://data/blueprints/scanner_wires.tres")
const TIP: Blueprint = preload("res://data/blueprints/precision_tip.tres")
const FRAME: Blueprint = preload("res://data/blueprints/lifting_frame.tres")
const BURNER: Blueprint = preload("res://data/blueprints/crucible_burner.tres")
const DRONE: Blueprint = preload("res://data/blueprints/hauler_drone.tres")

var player: Player
var fabricator: Fabricator


func run() -> void:
	SaveGame.load_progress({})
	_open({})
	await frames(20)
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	fabricator = get_fabricator()
	_check_hidden()
	check(fabricator.get_known_blueprints().size() == 1 and not fabricator.select(GAS), "only the nozzle is known at first")
	await _pocket()
	await _never_lost()
	await _insert()
	await _boosts()
	await _save()
	SaveGame.load_progress({})


## The yard, as a save (or a new game) opens it.
func _open(world: Dictionary) -> void:
	level = load(DEFAULT_LEVEL).instantiate()
	add_child(level)
	level.get_node("JunkField").process_mode = Node.PROCESS_MODE_DISABLED
	WorldSave.note_spawners(level)
	if not world.is_empty():
		WorldSave.restore(level, world)


## The tickets in the level: blueprint -> body.
func _tickets() -> Dictionary[Blueprint, VoxelBody]:
	var out: Dictionary[Blueprint, VoxelBody] = {}
	for body in bodies():
		var ticket := body.get_node_or_null("Collectible") as TicketCollectible
		if ticket != null:
			check(not out.has(ticket.blueprint), "there is one ticket for %s" % ticket.blueprint.display_name)
			out[ticket.blueprint] = body
	return out


func _check_hidden() -> void:
	var tickets := _tickets()
	check(tickets.size() == 8, "eight tickets are hidden in the yard (%d)" % tickets.size())
	for blueprint in tickets:
		if blueprint == FRAME:
			var at := tickets[blueprint].global_position
			check(at.y > 5.9 and at.y < 6.1, "the %s ticket lies on the lookout (%.2f m up)" % [blueprint.display_name, at.y])
			continue
		check(ContainerContents.is_attached(tickets[blueprint]), "the %s ticket is in a container" % blueprint.display_name)


func _pocket() -> void:
	var ticket := _tickets()[DRONE]
	# Out in the open: which shelf it is on, and what stands in front of it, is chance.
	ContainerContents.release_item(ticket)
	ticket.global_transform = Transform3D(Basis.IDENTITY, Vector3(-6, 0.02, -4))
	player.global_position = Vector3(-6, 0.05, -3)
	await frames(3)
	player.head.look_at(ticket.to_global(ticket.get_extent() * 0.5))
	await frames(3)
	var prompt := player.interact.get_prompt()
	check(prompt.contains("Take blueprint: Hauler drone"), "looking at it offers \"%s\"" % prompt)
	await tap(InputActions.INTERACT)
	await frames(3)
	check(Tickets.get_carried() == [DRONE] and not is_instance_valid(ticket), "E puts it in the pocket")
	check(not Tickets.pick_up(DRONE), "one of a kind")


func _never_lost() -> void:
	# Burning the locker out from around a ticket, and dropping one in the crucible.
	var ticket := spawn("res://data/props/tickets/gas_mix_ticket.tres", Vector3(-6, 0, -6))
	await frames(5)
	ticket.apply_heat_sphere(ticket.global_position, 0.5, 50.0)
	await frames(5)
	check(is_instance_valid(ticket) and ticket.solid_count == ticket.original.get_solid_count(), "a ticket doesn't burn")
	var crucible := get_tree().get_first_node_in_group(Crucible.GROUP) as Crucible
	ticket.global_position = crucible.melt_zone.global_position + Vector3(0, 0.3, 0)
	await frames(90)
	check(Tickets.get_carried().has(GAS) and not is_instance_valid(ticket), "in the crucible it goes to the pocket instead")
	ticket = spawn("res://data/props/tickets/large_gas_tank_ticket.tres", Vector3(60, -6, 60))
	await frames(40)
	check(Tickets.get_carried().has(TANK) and not is_instance_valid(ticket), "so does one that falls out of the world")


func _insert() -> void:
	var slot := level.find_children("*", "BlueprintSlot", true, false).front() as BlueprintSlot
	await frames(130)
	player.global_position = Vector3(0, 0.05, 0) + slot.to_global(Vector3(0, 0, 0.8)) * Vector3(1, 0, 1)
	await frames(3)
	player.head.look_at(slot.global_position)
	await frames(3)
	var prompt := player.interact.get_prompt()
	check(prompt.contains("Insert blueprint: Hauler drone"), "at the slot E offers \"%s\"" % prompt)
	await tap(InputActions.INTERACT)
	await frames(3)
	check(Tickets.is_known(DRONE) and not Tickets.get_carried().has(DRONE), "the ticket is used up, the blueprint known")
	check(fabricator.get_blueprint() == DRONE, "and shown on the plate")
	await tap(InputActions.INTERACT)
	await tap(InputActions.INTERACT)
	await frames(60)
	check(Tickets.get_carried().is_empty() and fabricator.get_known_blueprints().size() == 4, "the others go in one by one")
	check(slot.get_child_count() == 0 and not slot.enabled, "with none left the slot offers nothing")


func _boosts() -> void:
	Upgrades.set_level(UpgradeId.TORCH_POWER, 2)
	var bought := Upgrades.get_value(UpgradeId.TORCH_POWER, 1.0)
	var row := level.find_children("*", "UpgradeRow", true, false).front() as UpgradeRow
	fabricator.seconds_per_voxel = 0.001
	Slag.add(GAS.get_slag_cost())
	check(fabricator.select(GAS) and fabricator.start(), "the gas can be made")
	for i in 200:
		await frames(1)
		if fabricator.state == Fabricator.State.DONE:
			break
	fabricator.take(player)
	check(is_equal_approx(Upgrades.get_value(UpgradeId.TORCH_POWER, 1.0), bought * 2.0), "it doubles the torch's power on top of the levels bought")
	check((row.get_node("%Name") as Label).text.contains("x2"), "the workshop terminal shows it")
	for boost: Array in [[FRAME, UpgradeId.CARRY_STRENGTH, player.grab.get_lift_mass],
			[BURNER, UpgradeId.CRUCIBLE_HEAT, (get_tree().get_first_node_in_group(Crucible.GROUP) as Crucible).get_heat_multiplier]]:
		var value := boost[2] as Callable
		var before: float = value.call()
		Unlocks.grant((boost[0] as Blueprint).grants)
		check(is_equal_approx(value.call(), before * 2.0), "the %s doubles %s" % [boost[0].display_name, boost[1]])
	for blueprint: Blueprint in [TIP, FRAME, BURNER]:
		check(blueprint.get_slag_cost() < 1000, "the %s takes %d slag" % [blueprint.display_name, blueprint.get_slag_cost()])
	Tickets.learn(CABLES)
	Tickets.learn(SCANNER)
	check(CABLES.get_unavailable_reason() == "needs scanner", "a cartridge needs the scanner first")
	Unlocks.grant(UnlockId.SCANNER)
	check(CABLES.is_available() and player.scanner.is_owned(), "with it, it can be made")


func _save() -> void:
	var left := _tickets().keys().map(func(blueprint: Blueprint) -> StringName: return blueprint.id)
	left.sort()
	var world := WorldSave.capture(level)
	world.finish()
	var progress := SaveGame.save_progress()
	level.free()
	SaveGame.load_progress({})
	check(not Tickets.is_known(GAS) and Tickets.is_known(load("res://data/blueprints/wide_nozzle.tres")), "a new game forgets them")
	SaveGame.load_progress(bytes_to_var(var_to_bytes(progress)))
	_open(world.data)
	await frames(20)
	check(Tickets.is_known(GAS) and is_equal_approx(Upgrades.get_boost(UpgradeId.TORCH_POWER), 2.0), "known blueprints and boosts are saved")
	var back := _tickets().keys().map(func(blueprint: Blueprint) -> StringName: return blueprint.id)
	back.sort()
	check(back == left, "taken tickets don't come back, the others stay (%s)" % [back])
	# A save from before there were tickets: they are hidden in it now.
	(world.data.nodes as Dictionary).erase(^"Tickets/DroneTicket")
	level.free()
	_open(world.data)
	await frames(20)
	check(_tickets().has(DRONE), "an older save gets the tickets it lacks")
