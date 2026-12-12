extends TestCase
## The consoles beside the parts bin and the crucible, with the real player and input. The bin
## keeps what is dropped in until it is sold from its screen (one item, or everything); taking
## something back out takes it off the list. The crucible's screen shows what it is melting and
## offers only the crucible's upgrades. Both consoles run on generator power chained from the
## junction box, each with its own mains switch; switching one off doesn't cut the next.

var player: Player
var bin: PartsBin
var crucible: Crucible
var bin_screen: WorldScreen
var crucible_screen: WorldScreen


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	bin = get_tree().get_first_node_in_group(PartsBin.GROUP) as PartsBin
	crucible = get_tree().get_first_node_in_group(Crucible.GROUP) as Crucible
	for node in get_tree().get_nodes_in_group(WorldScreen.GROUP):
		var screen := node as WorldScreen
		if screen.content_root is PartsBinTerminal:
			bin_screen = screen
		elif screen.content_root is CrucibleTerminal:
			crucible_screen = screen
	check(bin_screen != null and crucible_screen != null, "the yard has a parts bin console and a crucible console")
	if bin_screen == null or crucible_screen == null:
		return
	await frames(40)
	check((bin_screen.content_root as PartsBinTerminal).bin == bin
			and (crucible_screen.content_root as CrucibleTerminal).crucible == crucible,
			"each console finds the machine beside it")
	check(bin_screen.powered and crucible_screen.powered, "both consoles have power")
	await fed_underground()
	await selling()
	await melting()
	await power_chain()
	await junk_keeps_clear()


## The vital feeds run under the yard: only short armoured risers show.
func fed_underground() -> void:
	for name in ["CableGeneratorJunction", "CableJunctionTerminal", "CableJunctionBinConsole", "CableBinConsoleCrucibleConsole"]:
		var wire := level.find_child(name, true, false) as Wire
		var risers := wire.get_bodies().all(func(run: VoxelBody) -> bool:
			return run.indestructible and run.global_position.y >= -0.001 and run.get_extent().y < 0.2)
		check(not wire.get_buried_route().is_empty() and risers and wire.conducts(),
				"%s runs underground with short armoured risers" % name)


func drop_in_bin(path: String, offset: Vector3) -> VoxelBody:
	return spawn(path, bin.global_position + Vector3.UP * 0.3 + offset)


func selling() -> void:
	var terminal := bin_screen.content_root as PartsBinTerminal
	var money := Wallet.money
	var radio := drop_in_bin("res://data/props/radio.tres", Vector3(-0.25, 0.0, 0.0))
	var toolbox := drop_in_bin("res://data/props/toolbox.tres", Vector3(0.25, 0.0, 0.0))
	await frames(60)
	check(is_instance_valid(radio) and is_instance_valid(toolbox) and is_equal_approx(Wallet.money, money),
			"things dropped in the bin stay there unsold")
	check(bin.get_items().size() == 2 and terminal.get_sell_button(radio) != null and terminal.get_sell_button(toolbox) != null,
			"the bin's screen lists them")

	# Take the toolbox back out.
	toolbox.global_position = bin.global_position + Vector3(0.0, 0.05, 2.0)
	await frames(10)
	check(bin.get_items() == [radio] and terminal.get_sell_button(toolbox) == null,
			"taking something out takes it off the list")

	var price := PartsBin.price_of(radio)
	await stand_at_screen(player, bin_screen, 0.7)
	await click_on_screen(player, bin_screen, terminal.get_sell_button(radio))
	await frames(2)
	note("sold the radio for %s" % Wallet.format(Wallet.money - money))
	check(not is_instance_valid(radio) and is_equal_approx(Wallet.money, money + price),
			"Sell on the screen sells that item for its price")

	var crate := drop_in_bin("res://data/props/small_crate.tres", Vector3.ZERO)
	toolbox.global_position = bin.global_position + Vector3(0.25, 0.4, 0.0)
	toolbox.linear_velocity = Vector3.ZERO
	await frames(60)
	var expected := bin.get_total()
	money = Wallet.money
	await click_on_screen(player, bin_screen, terminal.get_sell_all_button())
	await frames(2)
	check(bin.get_items().is_empty() and not is_instance_valid(crate) and not is_instance_valid(toolbox)
			and is_equal_approx(Wallet.money, money + expected), "SELL ALL empties the bin for the total")
	check(terminal.get_sell_all_button().disabled, "with the bin empty there is nothing to sell")


func melting() -> void:
	var terminal := crucible_screen.content_root as CrucibleTerminal
	var rows := terminal.upgrades.get_rows()
	check(rows.size() == 1 and rows[0].get_upgrade_id() == UpgradeId.CRUCIBLE_HEAT,
			"the crucible's screen offers only the crucible's upgrade")
	var melted_before := crucible.total_melted_kg
	spawn("res://data/props/small_crate.tres", crucible.global_position + Vector3.UP * 0.8)
	await frames(30)
	check(crucible.get_piece_count() == 1 and crucible.get_load_kg() > 1.0, "the crucible counts what is in the pool")
	await frames(240)
	note("melted %.1f kg at %.2f kg/s, paid %s" % [crucible.total_melted_kg - melted_before,
			crucible.get_melt_rate(), Wallet.format(crucible.total_earned)])
	check(crucible.total_melted_kg > melted_before and crucible.get_melt_rate() > 0.0 and crucible.total_earned > 0.0,
			"and how much it has melted and paid")

	Upgrades.set_level(UpgradeId.CRUCIBLE_HEAT, 0)
	Wallet.earn(Upgrades.get_cost(UpgradeId.CRUCIBLE_HEAT))
	await stand_at_screen(player, crucible_screen, 0.7)
	await click_on_screen(player, crucible_screen, rows[0].get_buy_button())
	await frames(15)
	var heat_label := terminal.get_node("%Heat") as Label
	check(Upgrades.get_level(UpgradeId.CRUCIBLE_HEAT) == 1 and heat_label.text == "%d%%" % roundi(crucible.get_heat_multiplier() * 100.0),
			"buying Crucible heat there raises the heat output shown (%s)" % heat_label.text)
	Upgrades.set_level(UpgradeId.CRUCIBLE_HEAT, 0)


func power_chain() -> void:
	var bin_device := bin_screen.get_parent() as ScreenDevice
	var crucible_device := crucible_screen.get_parent() as ScreenDevice
	bin_device.mains_on = false
	await frames(30)
	check(not bin_screen.powered and crucible_screen.powered,
			"switching the bin console off leaves the crucible console on (power passes through)")
	bin_device.mains_on = true
	var generator := level.find_children("*", "PowerSource", true, false).front() as PowerSource
	generator.running = false
	await frames(30)
	check(not bin_screen.powered and not crucible_screen.powered, "without the generator both go dark")
	generator.running = true
	await frames(40)
	check(bin_screen.powered and crucible_screen.powered, "and come back with it")
	var console := crucible_device.get_parent() as VoxelBody
	check(console.indestructible and not player.grab.can_hold(console), "the consoles are fixtures")


## The junk field doesn't drop junk onto the crucible's console.
func junk_keeps_clear() -> void:
	var field := level.get_node("JunkField") as JunkField
	var console := crucible_screen.get_parent().get_parent() as VoxelBody
	var beside := console.global_transform * (console.get_extent() * Vector3(0.5, 0.0, 0.5))
	check(field._near_fixture(beside) and not field._near_fixture(field.global_position + Vector3(-2.0, 0.0, 0.0)),
			"the junk field keeps junk off the console")
