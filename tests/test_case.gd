class_name TestCase
extends Node
## Base class for the tests in tests/cases. Override run(); call check() for every assertion.
## Tests are nodes in a running game, so autoloads, physics and the real levels work.

## A small flat yard with one of everything, which the tests know their way around in. The game's
## own yard can change without breaking them (yard_test looks after that one).
const DEFAULT_LEVEL := "res://tests/levels/test_yard.tscn"

var failures := 0
var checks := 0
## The level loaded by load_level(), freed after the test.
var level: Node


## The test. May await (frames(), timers).
func run() -> void:
	pass


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("    ok    " if ok else "    FAIL  ") + what)


## Logs a value worth seeing in the output (timings, prices).
func note(text: String) -> void:
	print("    ..    " + text)


func frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


## Sends an input action press or release, as the player's keys and buttons would.
func press(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)


## Presses and releases an action, a couple of frames apart.
func tap(action: StringName) -> void:
	press(action, true)
	await frames(2)
	press(action, false)
	await frames(2)


## Stands the player in front of a WorldScreen, distance meters out, looking straight ahead.
func stand_at_screen(player: Player, screen: WorldScreen, distance: float) -> void:
	var spot := screen.global_position + screen.global_basis.z * distance
	player.global_position = Vector3(spot.x, 0.05, spot.z)
	player.velocity = Vector3.ZERO
	player.rotation = Vector3.ZERO
	player.head.rotation = Vector3.ZERO
	await frames(2)


## Points the player's view at a spot on a screen (0..1 from its top left corner).
func look_at_screen(player: Player, screen: WorldScreen, uv: Vector2) -> void:
	player.head.look_at(screen.uv_to_world(uv))
	await frames(3)


## Clicks a button on a screen the way the player does: look at it, press the torch button.
func click_on_screen(player: Player, screen: WorldScreen, button: Control) -> void:
	await look_at_screen(player, screen, screen.pixel_to_uv(button.get_global_rect().get_center()))
	await tap(InputActions.TORCH)


## Instances a level under this test and lets its spawners run.
func load_level(path := DEFAULT_LEVEL, junk := false) -> Node:
	level = load(path).instantiate()
	add_child(level)
	if not junk and level.has_node("JunkField"):
		level.get_node("JunkField").process_mode = Node.PROCESS_MODE_DISABLED
	await frames(5)
	return level


## The yard's fabricator, restored: a level starts with it wrecked.
func get_fabricator() -> Fabricator:
	var fabricator := get_tree().get_first_node_in_group(Fabricator.GROUP) as Fabricator
	if fabricator != null:
		fabricator.restore_now()
	return fabricator


## Spawns a preset by path at a world position (bottom-centre pivot).
func spawn(preset_path: String, at: Vector3, yaw := 0.0) -> VoxelBody:
	var preset: VoxelBodyPreset = load(preset_path)
	return preset.spawn(level if level != null else self, Transform3D(Basis(Vector3.UP, yaw), at))


## A fixed hollow steel box of shipping container size (2.4 x 2.4 x 3.1 m, 3 cm voxels), for
## tests that need one very big body.
func spawn_big_box(at := Vector3(-3.0, 0.0, -3.5)) -> VoxelBody:
	var source := VoxelHollowBoxSource.new()
	source.size = Vector3i(80, 80, 104)
	var preset := ScrapPreset.new()
	preset.display_name = "Big box"
	preset.source = source
	preset.weathering = load("res://data/weathering/rusty_metal.tres").duplicate()
	preset.weathering.variants = 1
	preset.voxel_size = 0.03
	preset.density = 1050.0
	var body := preset.create_body()
	body.anchored = true
	return preset.place(body, level, Transform3D(Basis.IDENTITY, at))


## Removes the given grid cells of a body, each with a small sphere.
func cut(body: VoxelBody, cells: Array, radius := 0.022) -> void:
	for c: Vector3i in cells:
		body.carve_sphere(body.to_global((Vector3(c) + Vector3.ONE * 0.5) * body.voxel_size), radius)


## Every VoxelBody in the tree.
func bodies() -> Array[VoxelBody]:
	var out: Array[VoxelBody] = []
	for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
		var body := node as VoxelBody
		if body != null and not body.is_queued_for_deletion():
			out.append(body)
	return out


## Bookkeeping check over every body; returns the number of inconsistent bodies.
func inconsistent_bodies() -> int:
	var bad := 0
	for body in bodies():
		var problem := body.validate()
		if problem != "":
			note("%s: %s" % [body.name, problem])
			bad += 1
	return bad
