extends TestCase
## Containers and what is inside them (ContainerContents), and shut doors merged into loose
## cabinets (HingedDoor). A vending machine full of cans that tips over comes to rest like an
## empty one instead of creeping along the floor; what is inside rides along attached while it
## is shut; anything that comes to rest inside attaches; grabbing, cutting next to or editing an
## item lets it go, and so does tilting an open container.

const VENDING := "res://data/props/vending_machine.tres"
const FRIDGE := "res://data/props/fridge.tres"
const CHEST := "res://data/props/chest.tres"
const CAN := "res://data/props/tin_can.tres"

var player: Player


## Spawns a container at `at`, after clearing loose things left there by earlier checks.
func spawn_clear(path: String, at: Vector3) -> VoxelBody:
	for body in bodies():
		if not body.freeze or ContainerContents.is_attached(body):
			if body.global_position.distance_to(at) < 2.0:
				body.queue_free()
	await frames(2)
	return spawn(path, at)


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	player.global_position = Vector3(0.0, 0.05, 15.0)
	await toppled(VENDING, Vector3(12.0, 0.02, -12.0), 260.0)
	await toppled(FRIDGE, Vector3(8.0, 0.02, -12.0), 90.0)
	await drop_in()
	await releases()
	await tilt()


## Tips a full container over backwards; it must come to rest within a few seconds and stay.
func toppled(path: String, at: Vector3, shove: float) -> void:
	# Something inside for sure (the tables can roll empty).
	var preset: ScrapPreset = load(path)
	var contents: ContentsFeature
	for feature in preset.features:
		if feature is ContentsFeature:
			contents = feature
	var table := contents.table
	contents.table = table.duplicate()
	contents.table.empty_chance = 0.0
	var body := await spawn_clear(path, at)
	contents.table = table
	await frames(20)
	var holder := body.get_node("Contents") as ContainerContents
	var hinge := body.get_node("Hinge") as HingedDoor
	var items := holder.get_items()
	check(hinge.is_merged() and items.size() > 0,
			"%s: door part of its body, %d things inside attached" % [body.get_display_name(), items.size()])
	body.apply_impulse(Vector3(0.0, 0.0, -shove), body.global_transform * Vector3(body.get_extent().x * 0.5, body.get_extent().y * 0.95, 0.0) - body.global_position)
	var rest_at := -1.0
	for i in 8 * 60:
		await frames(1)
		var moving := not body.sleeping and (body.linear_velocity.length() > 0.02 or body.angular_velocity.length() > 0.05)
		if moving:
			rest_at = -1.0
		elif rest_at < 0.0:
			rest_at = i / 60.0
	var tipped := body.global_basis.y.y < 0.5
	var spot := body.global_position
	await frames(120)
	var creep := body.global_position.distance_to(spot)
	note("%s tipped %s, at rest from %.1f s, then moved %.3f m in 2 s" % [body.get_display_name(), tipped, rest_at, creep])
	check(tipped and rest_at >= 0.0 and rest_at < 5.0 and creep < 0.01,
			"%s tipped over full comes to rest and stays put" % body.get_display_name())
	check(items.all(func(item: VoxelBody) -> bool: return is_instance_valid(item) and ContainerContents.is_attached(item)),
			"and what is inside stayed attached (it is shut)")
	body.queue_free()
	await frames(2)


## A can dropped into an open chest attaches once it lies still; one dropped onto it rests on it.
func drop_in() -> void:
	var chest := await spawn_clear(CHEST, Vector3(4.0, 0.02, -12.0))
	await frames(20)
	var holder := chest.get_node("Contents") as ContainerContents
	for item in holder.get_items():
		item.queue_free()
	var hinge := chest.get_node("Hinge") as HingedDoor
	hinge.open()
	await frames(90)
	var inner := chest.global_transform * Vector3(chest.get_extent().x * 0.5, 0.25, chest.get_extent().z * 0.5)
	var can := spawn(CAN, inner)
	await frames(90)
	check(ContainerContents.is_attached(can) and can.freeze, "a can dropped into the chest attaches once it lies still")
	var second := spawn(CAN, can.global_transform * (can.get_extent() * 0.5) + Vector3(0.0, 0.2, 0.0))
	await frames(60)
	var gap := second.global_position.y - can.global_position.y
	note("second can rests %.2f m above the first" % gap)
	check(gap > can.get_extent().y * 0.8, "a can dropped on an attached one rests on it")
	chest.queue_free()
	await frames(2)


## Grabbing, cutting next to and editing an item let it go.
func releases() -> void:
	# Enough things inside for sure (the chest's table can roll empty).
	var preset: ScrapPreset = load(CHEST)
	var contents: ContentsFeature
	for feature in preset.features:
		if feature is ContentsFeature:
			contents = feature
	var table := contents.table
	contents.table = table.duplicate()
	contents.table.empty_chance = 0.0
	var chest := await spawn_clear(CHEST, Vector3(4.0, 0.02, -12.0))
	contents.table = table
	await frames(20)
	var holder := chest.get_node("Contents") as ContainerContents
	var items := holder.get_items()
	check(items.size() >= 3, "the chest has things inside (%d)" % items.size())
	if items.size() < 3:
		return
	var hinge := chest.get_node("Hinge") as HingedDoor
	hinge.open()
	await frames(90)

	# Grab one, with the real grab: aim at the top of each in turn until one is in clear view.
	var grabbed: VoxelBody = null
	for item in items:
		var top := item.global_transform * Vector3(item.get_extent().x * 0.5, item.get_extent().y, item.get_extent().z * 0.5)
		player.global_position = Vector3(top.x, 0.05, top.z + 0.7)
		player.rotation = Vector3.ZERO
		player.velocity = Vector3.ZERO
		await frames(2)
		player.head.look_at(top + Vector3.DOWN * 0.01)
		await frames(2)
		if player.grab.looked_at != item:
			continue
		press(InputActions.GRAB, true)
		await frames(3)
		grabbed = item
		break
	check(grabbed != null and player.grab.held == grabbed and not ContainerContents.is_attached(grabbed) and not grabbed.freeze,
			"grabbing a thing inside lets it go and the player holds it")
	press(InputActions.GRAB, false)
	player.global_position = Vector3(0.0, 0.05, 15.0)
	await frames(2)
	items.erase(grabbed)

	# A hole cut in the chest next to one.
	var near := items[0]
	# Right under it, through the chest's floor.
	var under := near.global_transform * Vector3(near.get_extent().x * 0.5, 0.0, near.get_extent().z * 0.5) + Vector3.DOWN * 0.01
	chest.carve_sphere(under, 0.03)
	await frames(2)
	var others_kept := items.slice(2).all(func(item: VoxelBody) -> bool: return ContainerContents.is_attached(item))
	check(not ContainerContents.is_attached(near), "a hole cut next to a thing lets it go")

	# Anything that edits it (torch, blast).
	var edited := items[1]
	edited.carve_sphere(edited.global_transform * Vector3.ZERO, 0.01)
	await frames(2)
	check(not ContainerContents.is_attached(edited) and not edited.freeze, "cutting into a thing lets it go")
	note("others stayed attached through the hole: %s" % others_kept)
	chest.queue_free()
	await frames(2)


## Tilted shut, things stay attached; tilted open, they come loose.
func tilt() -> void:
	for open in [false, true]:
		var chest := await spawn_clear(CHEST, Vector3(4.0, 0.02, -12.0))
		await frames(20)
		var holder := chest.get_node("Contents") as ContainerContents
		var items := holder.get_items()
		var hinge := chest.get_node("Hinge") as HingedDoor
		if open:
			hinge.open()
			await frames(90)
		chest.freeze = true
		# Front up, so an open lid leans further open rather than falling shut.
		chest.global_transform = chest.global_transform.rotated_local(Vector3.RIGHT, deg_to_rad(-40.0)).translated(Vector3.UP * 0.3)
		await frames(30)
		check(holder.is_closed() != open, "the chest is %s" % ("open" if open else "shut"))
		var attached := items.filter(func(item: VoxelBody) -> bool: return ContainerContents.is_attached(item)).size()
		if open:
			check(attached == 0 and items.size() > 0, "an open chest tilted 40 degrees lets its things go (%d of %d still attached)" % [attached, items.size()])
		else:
			check(attached == items.size() and items.size() > 0, "a shut chest tilted 40 degrees keeps them attached")
		for item in items:
			if is_instance_valid(item):
				item.queue_free()
		chest.queue_free()
		await frames(2)
