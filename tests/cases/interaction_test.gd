extends TestCase
## Using things: the locker door opens and closes, the generator, switch, cables and lamps in the
## yard work together, cutting a cable cuts the power, and a lamp with its bulb cut off stays dark.

var player: Player


## Press and release in the same frame.
func press_and_release(action: StringName) -> void:
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)


## Stands the player 1.2 m in front of a point at eye level-ish and looks at it.
func look_at_point(point: Vector3, from_direction := Vector3.BACK) -> void:
	var flat := Vector3(from_direction.x, 0.0, from_direction.z).normalized()
	player.global_position = Vector3(point.x, 0.05, point.z) + flat * 1.2
	await frames(2)
	player.look_at(Vector3(point.x, player.global_position.y, point.z))
	player.head.rotation = Vector3.ZERO
	player.head.look_at(point)
	await frames(2)


## What an exact ray along the interact tool's aim hits.
func _aimed_body() -> Object:
	var eye := player.interact
	var ray := PhysicsRayQueryParameters3D.create(eye.global_position,
			eye.global_position - eye.global_basis.z * eye.reach, eye.collision_mask, [player.get_rid()])
	return player.get_world_3d().direct_space_state.intersect_ray(ray).get("collider")


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	await frames(30)
	await _door()
	await _power()


func _door() -> void:
	var locker := spawn("res://data/props/locker.tres", Vector3(-6.0, 0.02, 2.0))
	await frames(20)
	var hinge := locker.get_node_or_null("Hinge") as HingedDoor
	check(hinge != null and hinge.is_merged() and hinge.door == null, "a shut locker door is part of the locker's body")
	if hinge == null:
		return
	check(not hinge.is_open(), "the door starts closed")
	await look_at_point(hinge.get_handle_position(), locker.global_basis.z)
	check(player.interact.focus != null, "the door can be used (%s)" % player.interact.get_prompt())
	press_and_release(InputActions.INTERACT)
	await frames(60)
	note("door open %.0f degrees" % rad_to_deg(hinge.get_angle()))
	check(is_instance_valid(hinge.door) and hinge.get_angle() > deg_to_rad(80.0), "it becomes its own body on the hinge and swings open")
	var count := locker.solid_count
	# The open door now sticks out sideways: look at it again.
	var door_center := hinge.door.global_transform * (hinge.door.get_extent() * 0.5)
	await look_at_point(door_center, hinge.door.global_basis.z)
	check(player.interact.get_prompt() == "[E] Close", "the open door offers to close")
	press_and_release(InputActions.INTERACT)
	await frames(90)
	note("door at %.0f degrees after closing" % rad_to_deg(hinge.get_angle()))
	check(hinge.get_angle() < deg_to_rad(5.0) and not hinge.is_open(), "and closes again")
	await frames(60)
	check(hinge.is_merged() and locker.solid_count > count, "shut and still, it goes back into the locker's body")
	# And opens again from there.
	await look_at_point(hinge.get_handle_position(), locker.global_basis.z)
	press_and_release(InputActions.INTERACT)
	await frames(60)
	check(hinge.get_angle() > deg_to_rad(80.0), "and opens again")


func _power() -> void:
	var power := level.get_node("Power")
	# The yard lamps are dusk-to-dawn: night, held still.
	var cycle := DayNightCycle.find(get_tree())
	cycle.running = false
	cycle.time_of_day = 0.5
	cycle.apply()
	await frames(10)
	var lamps: Array[PowerLamp] = []
	for node in power.find_children("*", "PowerLamp", true, false):
		lamps.append(node)
	var switch := power.find_children("*", "PowerSwitch", true, false).front() as PowerSwitch
	check(lamps.size() == 2 and switch != null, "the yard has a switch and two lamps")
	PowerGrid.refresh()
	check(not lamps[0].is_lit() and not lamps[1].is_lit(), "lamps start dark (switch off)")

	# Aiming a hair beside the post still counts: the aim is a thin sphere, not a pixel. Turn
	# from the handle until an exact ray just misses the post, then a little further.
	await look_at_point(switch.get_node("Handle").global_position, switch.body.global_basis.z)
	var base_yaw := player.rotation.y
	var misses := 0
	var step := 0
	while misses < 4 and step < 120:
		player.rotation.y = base_yaw - deg_to_rad(0.25 * step)
		misses = misses + 1 if _aimed_body() != switch.body else 0
		step += 1
	# Back to the second step past the edge: about a centimetre beside the post.
	player.rotation.y = base_yaw - deg_to_rad(0.25 * (step - 3))
	await frames(2)
	note("exact ray at the near miss: %s" % _aimed_body())
	check(player.interact.focus != null, "a near miss beside the switch still finds it")
	await look_at_point(switch.get_node("Handle").global_position, switch.body.global_basis.z)
	check(player.interact.focus != null, "the switch can be used (%s)" % player.interact.get_prompt())
	press_and_release(InputActions.INTERACT)
	await frames(5)
	check(switch.on, "pressing E flips the switch")
	check(lamps[0].is_lit() and lamps[1].is_lit(), "both lamps light up through the cables")
	# Dusk to dawn: by day they are off though powered, and come back on when it gets dark.
	cycle.time_of_day = 0.0
	cycle.apply()
	await frames(2)
	var by_day := lamps[0].is_lit() or lamps[1].is_lit() or lamps[0].light.visible
	cycle.time_of_day = 0.5
	cycle.apply()
	await frames(2)
	check(not by_day and lamps[0].is_lit() and lamps[1].is_lit() and lamps[0].light.visible,
			"by day the powered lamps stay off; when it gets dark they come on")

	# Cut the cable between the two lamps: the far lamp goes dark, the near one stays lit.
	var cable := power.get_node("CableLampLamp") as Wire
	var middle := cable.get_route_point(0.5)
	for run in cable.get_bodies():
		run.carve_sphere(middle, 0.05)
	await frames(10)
	var lit := []
	for lamp in lamps:
		lit.append(lamp.is_lit())
	note("after cutting the lamp-to-lamp cable: %s" % [lit])
	check(not cable.conducts(), "a cut cable no longer conducts")
	check(lit.count(true) == 1, "power stops at the cut")

	# The lit lamp loses its bulb.
	var lit_lamp: PowerLamp = lamps[0] if lamps[0].is_lit() else lamps[1]
	var bulb := lit_lamp.body.to_global(Vector3(4.0, 165.5, 36.0) * lit_lamp.body.voxel_size)
	lit_lamp.body.carve_sphere(bulb, 0.06)
	await frames(10)
	check(not lit_lamp.is_lit(), "a lamp without its bulb stays dark")

	# The generator stops: nothing has power.
	var generator := power.find_children("*", "PowerSource", true, false).front() as PowerSource
	generator.running = false
	await frames(5)
	check(not switch.powered, "stopping the generator cuts everything")
