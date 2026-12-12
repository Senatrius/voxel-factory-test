extends TestCase
## Crouching (hold Ctrl), with the real input: the capsule shortens from the top, the eyes come
## down, the player moves slower and can't run or jump. Letting go under something stays down
## until the standing capsule is clear, even when the thing overhead only catches the edge of
## it (a ray straight up would miss it). Crouched, the bottom shelf of a fridge is in view.

const FRIDGE := "res://data/props/fridge.tres"

var player: Player


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	await _stand_at(Vector3(-4.0, 0.05, 15.0))
	await crouch_and_stand()
	await overhead()
	await bottom_shelf()


func crouch_and_stand() -> void:
	var standing_head := player.head.position.y
	press(InputActions.CROUCH, true)
	await frames(40)
	var shape := (player.get_node("CollisionShape3D") as CollisionShape3D)
	var capsule := shape.shape as CapsuleShape3D
	var top := shape.position.y + capsule.height * 0.5
	note("crouched: capsule top %.2f m, eyes %.2f m (standing %.2f m)" % [top, player.head.position.y, standing_head])
	check(player.is_crouched() and absf(top - Player.CROUCH_HEIGHT) < 0.001 and absf(shape.position.y - capsule.height * 0.5) < 0.001,
			"holding crouch shortens the capsule from the top (feet stay on the floor)")
	check(player.head.position.y < 1.0, "and brings the eyes down")
	# Slower, and running doesn't help.
	var start := player.global_position
	press(InputActions.RUN, true)
	press(InputActions.MOVE_FORWARD, true)
	await frames(60)
	press(InputActions.MOVE_FORWARD, false)
	press(InputActions.RUN, false)
	var moved := Vector2(player.global_position.x - start.x, player.global_position.z - start.z).length()
	note("crouch-ran %.2f m in 1 s" % moved)
	check(moved > 1.0 and moved < Player.CROUCH_SPEED + 0.1, "it moves at crouching speed, even holding run")
	await frames(10)
	tap(InputActions.JUMP)
	await frames(10)
	check(player.global_position.y < 0.1, "and doesn't jump")
	press(InputActions.CROUCH, false)
	await frames(40)
	check(not player.is_crouched() and is_equal_approx(capsule.height, Player.STAND_HEIGHT) and player.head.position.y > 1.7,
			"letting go stands up")


## A beam at 1.3 m over the edge of the player (12 cm into the standing capsule, clear of its
## middle): letting go there keeps them down, stepping out from under it stands them up.
func overhead() -> void:
	await _stand_at(Vector3(-4.0, 0.05, 15.0))
	press(InputActions.CROUCH, true)
	await frames(20)
	var beam := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 0.2, 1.0)
	shape.shape = box
	beam.add_child(shape)
	level.add_child(beam)
	beam.global_position = player.global_position + Vector3(0.4 - 0.12 + 0.5, 1.3, 0.0)
	await frames(2)
	var ray := PhysicsRayQueryParameters3D.create(player.global_position + Vector3.UP * 0.5, player.global_position + Vector3.UP * 2.0)
	ray.exclude = [player.get_rid()]
	var straight_up := get_viewport().get_world_3d().direct_space_state.intersect_ray(ray)
	press(InputActions.CROUCH, false)
	await frames(30)
	check(straight_up.is_empty() and player.is_crouched(),
			"letting go under a beam that only catches the edge keeps the player down (a ray straight up sees nothing)")
	player.global_position += Vector3(-1.0, 0.0, 0.0)
	await frames(30)
	check(not player.is_crouched(), "out from under it, they stand up")
	beam.queue_free()


## The bottom shelf of an open fridge, 1.2 m away: standing, the glass shelf above it is in the
## way; crouched, what is on it is in view and E takes it.
func bottom_shelf() -> void:
	var preset: ScrapPreset = load(FRIDGE)
	var contents: ContentsFeature
	for feature in preset.features:
		if feature is ContentsFeature:
			contents = feature
	var table := contents.table
	contents.table = table.duplicate()
	contents.table.empty_chance = 0.0
	var fridge := spawn(FRIDGE, Vector3(-6.0, 0.02, 10.0))
	contents.table = table
	await frames(20)
	(fridge.get_node("Hinge") as HingedDoor).open()
	await frames(90)
	var items := (fridge.get_node("Contents") as ContainerContents).get_items()
	items.sort_custom(func(a: VoxelBody, b: VoxelBody) -> bool: return a.global_position.y < b.global_position.y)
	var can := items[0]
	var centre := can.global_transform * (can.get_extent() * 0.5)
	await _stand_at(Vector3(centre.x, 0.05, centre.z) + fridge.global_basis.z * 1.2)
	player.head.look_at(centre)
	await frames(3)
	var standing := player.interact.get_prompt()
	press(InputActions.CROUCH, true)
	await frames(40)
	player.head.look_at(centre)
	await frames(3)
	var crouched := player.interact.get_prompt()
	note("standing: \"%s\", crouched: \"%s\"" % [standing, crouched])
	# A can ("Take out") or, now and then, a wad of cash ("Take $25.00").
	check(standing == "" and crouched.begins_with("[E] Take"), "the bottom shelf's thing is out of view standing, in view crouched")
	press(InputActions.CROUCH, false)
	fridge.queue_free()


func _stand_at(at: Vector3) -> void:
	player.global_position = at
	player.rotation = Vector3.ZERO
	player.head.rotation = Vector3.ZERO
	player.velocity = Vector3.ZERO
	await frames(5)
