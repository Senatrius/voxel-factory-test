extends TestCase
## The scanner, with real input: Tab takes it out (the torch is put away while it is out) and
## puts it back, R cycles its modes. Wires mode draws every cable, buried ones too, with the way
## power flows in each, and follows the grid as it changes (a switch, a cut cable, the
## generator). Components mode boxes the parts inside things nearby and labels the ones you look
## at with their condition.

var player: Player
var scanner: ScannerTool


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	scanner = player.scanner
	Unlocks.reset()
	await frames(2)
	await tap(InputActions.SCANNER)
	check(not scanner.active, "without a scanner Tab does nothing")
	Unlocks.grant(UnlockId.SCANNER)
	check(scanner.get_modes().size() == 1 and scanner.get_mode() is ComponentScanMode, "it comes with the components mode")
	Unlocks.grant(UnlockId.SCANNER_WIRES)
	scanner.next_mode()
	await frames(20)
	await taking_it_out()
	await wires()
	await components()
	await tap(InputActions.SCANNER)
	await frames(3)
	check(not scanner.active and not player.torch.holstered, "Tab puts it away and the torch comes back")
	check(scanner.get_modes().all(func(mode: ScannerMode) -> bool: return mode.get_child_count() == 0 or not mode.visible),
			"and its overlays are gone")
	Unlocks.reset()


func taking_it_out() -> void:
	check(not scanner.active, "the scanner starts put away")
	await tap(InputActions.SCANNER)
	check(scanner.active and player.torch.holstered, "Tab takes it out and puts the torch away")
	check(scanner.get_mode() is WireScanMode, "it is in Wires mode")
	var hud := level.find_children("*", "GameHud", true, false).front() as GameHud
	await frames(2)
	var banner := hud.get_node("%Scanner") as Label
	check(banner.visible and banner.text.contains("WIRES"), "the HUD shows the mode ('%s')" % banner.text)
	# The torch doesn't light while the scanner is out.
	press(InputActions.TORCH, true)
	await frames(10)
	# Not even "nothing in range": it doesn't try.
	check(player.torch.power == 0.0 and player.torch.hint == "", "the torch stays off while scanning")
	press(InputActions.TORCH, false)
	await frames(2)


func flow_of(name: String) -> float:
	var wire := level.find_child(name, true, false) as Wire
	var line := (scanner.get_mode() as WireScanMode).get_line(wire)
	return line.get_instance_shader_parameter(&"flow") if line != null else NAN


func wires() -> void:
	var mode := scanner.get_mode() as WireScanMode
	var all_drawn := PowerGrid.get_wires().all(func(wire: Wire) -> bool: return mode.get_line(wire) != null)
	check(all_drawn and PowerGrid.get_wires().size() == 9, "every cable is drawn, buried ones too (9 in the yard)")
	await frames(20)
	check(flow_of("CableGeneratorJunction") == 1.0 and flow_of("CableJunctionTerminal") == 1.0,
			"power runs from the generator to the junction and on to the terminal")
	check(flow_of("CableGeneratorSwitch") == 1.0 and flow_of("CableSwitchLamp") == 0.0,
			"with the yard switch off the cable to the switch is live, the lamp cables beyond it are not")
	var switch := level.find_children("*", "PowerSwitch", true, false).front() as PowerSwitch
	switch.on = true
	PowerGrid.mark_dirty()
	await frames(20)
	check(flow_of("CableSwitchLamp") == 1.0 and flow_of("CableLampLamp") == 1.0, "switching it on lights them up")
	var lamp_cable := level.find_child("CableLampLamp", true, false) as Wire
	for run in lamp_cable.get_bodies():
		run.carve_sphere(lamp_cable.get_route_point(0.5), 0.05)
	await frames(20)
	check(flow_of("CableLampLamp") == 0.0, "a cut cable goes dark")
	var generator := level.find_children("*", "PowerSource", true, false).front() as PowerSource
	generator.running = false
	await frames(20)
	check(flow_of("CableGeneratorJunction") == 0.0 and flow_of("CableJunctionTerminal") == 0.0,
			"with the generator off nothing is live")
	generator.running = true
	switch.on = false
	await frames(20)


func components() -> void:
	await tap(InputActions.TOOL_MODE)
	var mode := scanner.get_mode() as ComponentScanMode
	check(mode != null, "R switches to Components mode")
	if mode == null:
		return
	var ac_unit: VoxelBody = null
	for body in bodies():
		if body.preset != null and body.preset.resource_path.ends_with("ac_unit.tres"):
			ac_unit = body
	player.global_position = ac_unit.global_transform * (ac_unit.get_extent() * Vector3(0.5, 0.0, 0.5)) + Vector3(-1.2, 0.05, 0.6)
	player.rotation = Vector3.ZERO
	await frames(2)
	player.head.look_at(ac_unit.global_transform * (ac_unit.get_extent() * 0.5))
	await frames(30)
	var ac_parts := mode.get_shown().filter(func(entry: Array) -> bool: return entry[0] == ac_unit)
	var labels := ac_parts.map(func(entry: Array) -> String: return entry[2])
	note("AC unit shows %s" % [labels])
	check(ac_parts.size() == 3, "the AC unit's three parts are boxed")
	check(labels.any(func(text: String) -> bool: return text.begins_with("Compressor 100%")),
			"looking at it labels them with their condition")
	# Damage the compressor: its label follows.
	var slot := -1
	for s in ac_unit.tags.parts.size():
		if ac_unit.tags.parts[s] != null and ac_unit.tags.parts[s].display_name == "Compressor":
			slot = s
	var box: AABB = ac_unit.get_part_bounds()[slot]
	ac_unit.carve_sphere(ac_unit.global_transform * box.get_center(), 0.06)
	await frames(30)
	var compressor := mode.get_shown().filter(func(entry: Array) -> bool: return entry[0] == ac_unit and entry[1] == slot)
	note("after a cut: %s" % compressor[0][2])
	check(not compressor.is_empty() and not compressor[0][2].begins_with("Compressor 100%"), "and shows the damage")
