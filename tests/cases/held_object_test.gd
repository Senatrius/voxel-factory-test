extends TestCase
## Held things against the world and the player: a fast swing doesn't push a held radio through
## a shelf sheet, and something dropped inside the player's capsule neither launches the player
## nor stays passable once they walk clear of it. Walking into small loose things pushes them
## along at walking pace instead of flinging them away.

var player: Player


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	await swing_into_shelf()
	await drop_at_feet()
	await walk_into_small_thing()


## Spawns path ahead of the player at player_spot and grabs it, a few tries since the grab ray
## needs the body settled under the crosshair. Returns null if it never takes.
func grab_item(path: String, item_spot: Vector3, player_spot: Vector3) -> VoxelBody:
	for attempt in 3:
		player.global_position = player_spot
		player.rotation = Vector3.ZERO
		player.velocity = Vector3.ZERO
		player.head.rotation = Vector3.ZERO
		var item := spawn(path, item_spot)
		await frames(15)
		player.head.look_at(item.global_transform * (item.get_extent() * 0.5))
		await frames(2)
		press(InputActions.GRAB, true)
		await frames(2)
		if player.grab.held == item:
			return item
		press(InputActions.GRAB, false)
		item.queue_free()
		await frames(2)
	return null


## Held over a shelf, then swung down onto it in a single frame.
func swing_into_shelf() -> void:
	var grab := player.grab
	var preset: VoxelBodyPreset = load("res://data/props/shelving.tres")
	var shelf := preset.create_body()
	shelf.anchored = true
	preset.place(shelf, level, Transform3D(Basis.IDENTITY, Vector3(-7.5, 0, -13.75)))
	await frames(10)
	for body in bodies():
		if body != shelf and body.global_position.distance_to(shelf.global_position) < 2.5:
			body.queue_free()
	await frames(2)
	var radio := await grab_item("res://data/props/radio.tres", Vector3(-7.5, 0.02, -12.4), Vector3(-7.5, 0.05, -11.4))
	check(radio != null, "grabbing the radio")
	if radio == null:
		return
	# Lift it in the open first, then walk up to the shelf carrying it over the top.
	grab._distance = 1.15
	player.head.rotation.x = deg_to_rad(15.0)
	await frames(60)
	for i in 24:
		player.global_position.z -= 0.05
		await frames(1)
	await frames(30)
	var above := radio.global_position.y
	player.head.rotation.x = deg_to_rad(-45.0)
	# Collision is checked once per step: travel per step must stay under half the thinnest side.
	var extent := radio.get_extent()
	var thinnest := minf(extent.x, minf(extent.y, extent.z))
	var longest_step := 0.0
	# The centre of mass: the origin is a corner, which spin moves too.
	var last := radio.global_transform * radio.center_of_mass
	for i in 40:
		await frames(1)
		var now := radio.global_transform * radio.center_of_mass
		longest_step = maxf(longest_step, now.distance_to(last))
		last = now
	note("longest step %.3f m, radio %.3f m thin" % [longest_step, thinnest])
	check(longest_step < thinnest * 0.5, "a held thing never moves more than half its thickness per step")
	press(InputActions.GRAB, false)
	await frames(120)
	note("radio %.2f m -> %.2f m" % [above, radio.global_position.y])
	check(radio.global_position.y > 1.2, "a held radio swung hard onto a shelf lands on it, not through it")
	radio.queue_free()
	shelf.queue_free()
	await frames(2)


## Held low in front of the feet, walked into, and let go inside the capsule.
func drop_at_feet() -> void:
	var grab := player.grab
	var toolbox := await grab_item("res://data/props/toolbox.tres", Vector3(-10.0, 0.02, 9.0), Vector3(-10.0, 0.05, 10.0))
	check(toolbox != null, "grabbing the toolbox")
	if toolbox == null:
		return
	grab._distance = 1.3
	player.head.rotation.x = deg_to_rad(-85.0)
	await frames(40)
	press(InputActions.MOVE_FORWARD, true)
	await frames(10)
	press(InputActions.GRAB, false)
	await frames(1)
	check(player in toolbox.get_collision_exceptions(), "dropped inside the player, it stays passable")
	var rise := 0.0
	for i in 90:
		await frames(1)
		rise = maxf(rise, player.get_real_velocity().y)
	press(InputActions.MOVE_FORWARD, false)
	await frames(5)
	note("player's fastest rise %.2f m/s" % rise)
	check(rise < 1.0, "dropping something at your feet doesn't launch you")
	check(player.global_position.distance_to(toolbox.global_position) > 1.0 \
			and not player in toolbox.get_collision_exceptions(),
			"once you're clear of it, it's solid again")
	toolbox.queue_free()
	await frames(2)


## Walks into a tin can (about 0.1 kg). The push used to be a fixed force, which flung light
## things off at well over 100 m/s; now they go no faster than the player.
func walk_into_small_thing() -> void:
	var spot := Vector3(-6.0, 0.05, 12.0)
	player.global_position = spot
	player.rotation = Vector3.ZERO
	player.velocity = Vector3.ZERO
	player.head.rotation = Vector3.ZERO
	var can := spawn("res://data/props/tin_can.tres", spot + Vector3(0.0, 0.0, -0.8))
	await frames(20)
	var fastest := 0.0
	press(InputActions.MOVE_FORWARD, true)
	for i in 90:
		await frames(1)
		if is_instance_valid(can):
			fastest = maxf(fastest, can.linear_velocity.length())
	press(InputActions.MOVE_FORWARD, false)
	var moved := can.global_position.distance_to(spot + Vector3(0.0, 0.0, -0.8)) if is_instance_valid(can) else 0.0
	note("tin can pushed %.2f m, fastest %.1f m/s" % [moved, fastest])
	check(moved > 0.2 and fastest < Player.RUN_SPEED + 1.0, "walking into a tin can pushes it along, no faster than the player")
	if is_instance_valid(can):
		can.queue_free()
	await frames(2)

