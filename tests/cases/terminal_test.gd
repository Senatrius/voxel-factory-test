extends TestCase
## Screens in the world, with the real player and input: looking at the workshop terminal puts
## its cursor on the screen and slows mouse look; the torch button clicks its buttons (buying an
## upgrade) instead of lighting the torch; a press dragged off the screen doesn't click; and the
## terminal and the generator can't be cut, blasted or grabbed.

var player: Player
var screen: WorldScreen


func press(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	screen = get_tree().get_first_node_in_group(WorldScreen.GROUP) as WorldScreen
	check(screen != null and screen.content_root is WorkshopTerminal, "the yard has a workshop terminal")
	if screen == null:
		return
	await frames(30)
	await use_screen()
	await drag_off()
	await fixtures()


## Stands the player in front of the screen, distance meters from it.
func stand_in_front(distance: float) -> void:
	var spot := screen.global_position + screen.global_basis.z * distance
	player.global_position = Vector3(spot.x, 0.05, spot.z)
	player.velocity = Vector3.ZERO
	player.rotation = Vector3.ZERO
	player.head.rotation = Vector3.ZERO
	await frames(2)


## Points the view at a spot on the screen (0..1 from its top left corner).
func look_at_uv(uv: Vector2) -> void:
	player.head.look_at(screen.uv_to_world(uv))
	await frames(3)


func buy_button_uv(row: UpgradeRow) -> Vector2:
	return screen.pixel_to_uv(row.get_buy_button().get_global_rect().get_center())


func use_screen() -> void:
	var pointer := player.pointer
	var row: UpgradeRow = (screen.content_root as WorkshopTerminal).upgrades.get_rows()[0]
	var id := row.get_upgrade_id()
	Upgrades.set_level(id, 0)
	Wallet.earn(100.0)

	await stand_in_front(0.75)
	await look_at_uv(Vector2(0.3, 0.95))
	check(pointer.is_pointing() and pointer.screen == screen and screen.is_pointed_at(),
			"looking at the screen puts its cursor on it")
	check(is_equal_approx(pointer.get_look_scale(), pointer.look_sensitivity),
			"mouse look slows down over a screen (x%.2f)" % pointer.get_look_scale())

	var level_before := Upgrades.get_level(id)
	var money_before := Wallet.money
	press(InputActions.TORCH, true)
	await frames(10)
	# Not just "can't cut this": the torch doesn't fire at all.
	check(player.torch.power == 0.0 and player.torch.hint == "", "the torch stays off while clicking a screen")
	press(InputActions.TORCH, false)
	await frames(2)
	check(Upgrades.get_level(id) == level_before, "clicking empty screen buys nothing")

	var cost := Upgrades.get_cost(id)
	await look_at_uv(buy_button_uv(row))
	press(InputActions.TORCH, true)
	await frames(2)
	press(InputActions.TORCH, false)
	await frames(2)
	note("bought %s for %s" % [id, Wallet.format(money_before - Wallet.money)])
	check(Upgrades.get_level(id) == level_before + 1 and is_equal_approx(Wallet.money, money_before - cost),
			"clicking a buy button on the screen buys the upgrade")

	player.head.rotation = Vector3(deg_to_rad(40.0), 0.0, 0.0)
	await frames(3)
	check(not pointer.is_pointing() and not screen.is_pointed_at() and pointer.get_look_scale() == 1.0,
			"looking away takes the cursor off the screen")
	Upgrades.set_level(id, 0)


## A press on a button that ends off the screen doesn't click it.
func drag_off() -> void:
	var pointer := player.pointer
	var row: UpgradeRow = (screen.content_root as WorkshopTerminal).upgrades.get_rows()[0]
	var id := row.get_upgrade_id()
	await stand_in_front(0.75)
	await look_at_uv(buy_button_uv(row))
	press(InputActions.TORCH, true)
	await frames(2)
	player.head.rotation = Vector3(deg_to_rad(40.0), 0.0, 0.0)
	await frames(3)
	check(pointer.screen == screen, "a press keeps the screen while the view leaves it")
	press(InputActions.TORCH, false)
	await frames(3)
	check(Upgrades.get_level(id) == 0, "releasing off the button doesn't click it")
	check(not pointer.is_pointing(), "after the release the screen lets go")


func fixtures() -> void:
	var terminal := screen.get_parent() as VoxelBody
	check(terminal != null and terminal.indestructible, "the terminal is indestructible")
	if terminal == null:
		return
	var mass := terminal.mass
	# The cabinet door, below the screen.
	var door := terminal.to_global(Vector3(20.0, 30.0, 23.5) * terminal.voxel_size)
	var spot := door + terminal.global_basis.z * 0.6
	player.global_position = Vector3(spot.x, 0.05, spot.z)
	player.rotation = Vector3.ZERO
	await frames(2)
	player.head.look_at(door)
	await frames(2)
	press(InputActions.TORCH, true)
	await frames(30)
	check(player.torch.hint == "Torch: can't cut this" and player.torch.power == 0.0,
			"the torch doesn't light on the terminal ('%s')" % player.torch.hint)
	press(InputActions.TORCH, false)
	await frames(2)
	check(not player.grab.can_hold(terminal), "the terminal can't be grabbed")

	player.global_position = Vector3(spot.x, 0.05, spot.z) + terminal.global_basis.z * 6.0
	Blast.detonate(level, door + terminal.global_basis.z * 0.2, load("res://data/blasts/fuel_can.tres"))
	await frames(30)
	check(is_equal_approx(terminal.mass, mass) and terminal.carve_sphere(door, 0.3) == 0,
			"blasts and carving leave it whole")

	var generator: VoxelBody = null
	for body in bodies():
		if body.preset != null and body.preset.resource_path == "res://data/props/generator.tres":
			generator = body
	check(generator != null and generator.indestructible, "the generator is indestructible")
