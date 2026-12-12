extends TestCase
## The head torch (F, real input) turns on and off and points where the player looks; and the
## physics step cap is set, so a heavy moment slows the game instead of collapsing the frame rate.


func run() -> void:
	await load_level()
	var player := get_tree().get_first_node_in_group(Player.GROUP) as Player
	var light := player.flashlight
	check(light != null and not light.is_on(), "the head torch starts off")
	await tap(InputActions.FLASHLIGHT)
	note("after F: on %s" % light.is_on())
	check(light.is_on() and light.shadow_enabled, "F turns it on (with shadows)")
	player.head.rotation.x = deg_to_rad(-30.0)
	await frames(2)
	var aim := -light.global_basis.z
	var view := -player.camera.global_basis.z
	check(aim.dot(view) > 0.999, "it points where the player looks")
	await tap(InputActions.FLASHLIGHT)
	check(not light.is_on(), "F again turns it off")
	check(ProjectSettings.get_setting("physics/common/max_physics_steps_per_frame") == 4,
			"physics catches up at most 4 steps a frame")
