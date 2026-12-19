extends Node
## Benchmark (not in the suite): the fully upgraded wide nozzle swept across the front of a
## fully stocked vending machine for STRIP_SECONDS (6), as in the developer's report: glass,
## lanes and a dozen cans woken and cut at once. Prints frame time per physics step (unpaced:
## run with --fixed-fps 60, so frame time is the cost) and where it went (VoxelProfile).
## Env: STRIP_SECONDS, VOXEL_NATIVE=0, CATCHUP=4 (physics at 4 x 60 steps a second, so every
## frame runs 4 steps, as when a slow PC catches up; then times are per frame, not per step).

const SPOT := Vector3(-8.0, 0.05, -15.0)

## Timestamps at the start and end of each step's script callbacks (Marker nodes run first and
## last): the gap from one step's end to the next one's start is the engine's physics step.
var _callbacks_start := 0
var _callbacks_end := 0
var _engine_usec := 0
var _scripts_usec := 0


class Marker:
	extends Node
	var on_tick: Callable

	func _physics_process(_delta: float) -> void:
		on_tick.call()


func _ready() -> void:
	var first := Marker.new()
	first.process_physics_priority = -100000
	first.on_tick = func() -> void:
		var now := Time.get_ticks_usec()
		if _callbacks_end > 0:
			_engine_usec = now - _callbacks_end
		_callbacks_start = now
	add_child(first)
	var final_marker := Marker.new()
	final_marker.process_physics_priority = 100000
	final_marker.on_tick = func() -> void:
		_callbacks_end = Time.get_ticks_usec()
		_scripts_usec = _callbacks_end - _callbacks_start
	add_child(final_marker)
	var level: Node = load("res://levels/yard/yard.tscn").instantiate()
	level.get_node("JunkField").process_mode = Node.PROCESS_MODE_DISABLED
	add_child(level)
	for i in 10:
		await get_tree().physics_frame
	for id: StringName in [UpgradeId.TORCH_POWER, UpgradeId.FLAME_WIDTH, UpgradeId.TORCH_RANGE]:
		Upgrades.set_level(id, Upgrades.get_def(id).max_level)
	Unlocks.grant(UnlockId.WIDE_NOZZLE)
	var player := get_tree().get_first_node_in_group(Player.GROUP) as Player
	var torch := player.torch
	torch.use_tip(load("res://data/torch_tips/wide_nozzle.tres"))
	ContainerContents.records_enabled = false
	var preset: VoxelBodyPreset = load("res://data/props/vending_machine.tres")
	for feature in preset.features:
		if feature is ContentsFeature:
			(feature as ContentsFeature).table.empty_chance = 0.0
	var machine := preset.spawn(level, Transform3D(Basis(Vector3.UP, PI), SPOT))
	for i in 60:
		await get_tree().physics_frame
	var contents := machine.get_node("Contents") as ContainerContents
	print("STRIP vending machine, %d cans seated, torch %s" % [contents.get_items().size(), torch.get_tip().display_name])
	player.global_position = SPOT + Vector3(0.0, 0.0, -1.3)
	player.rotation = Vector3(0.0, PI, 0.0)
	player.head.rotation.x = deg_to_rad(10.0)
	for i in 30:
		await get_tree().physics_frame
	var seconds := float(OS.get_environment("STRIP_SECONDS")) if OS.get_environment("STRIP_SECONDS") != "" else 6.0
	var catchup := int(OS.get_environment("CATCHUP")) if OS.get_environment("CATCHUP") != "" else 1
	if catchup > 1:
		Engine.physics_ticks_per_second = 60 * catchup
		Engine.max_physics_steps_per_frame = catchup
		print("STRIP catching up: %d physics steps per frame" % catchup)
	VoxelProfile.enabled = true
	VoxelProfile.take()
	Input.action_press(InputActions.TORCH)
	var frames := PackedFloat32Array()
	var totals := {}
	var worst_ms := 0.0
	var worst_sections := {}
	var awake_max := 0
	var steps_log: Array = []
	var engine_total := 0.0
	var scripts_total := 0.0
	var last := Time.get_ticks_usec()
	var steps := int(seconds * 60.0)
	for f in steps:
		# Sweep across the front, up and down a little.
		var t := float(f) / 60.0
		player.rotation.y = PI + sin(t * 1.6) * 0.3
		player.head.rotation.x = deg_to_rad(-15.0 + 25.0 * sin(t * 0.9))
		if catchup > 1:
			await get_tree().process_frame
		else:
			await get_tree().physics_frame
		var now := Time.get_ticks_usec()
		var ms := (now - last) / 1000.0
		last = now
		frames.append(ms)
		var sections := VoxelProfile.take()
		for s: StringName in sections:
			totals[s] = totals.get(s, 0) + int(sections[s][0])
		if ms > worst_ms:
			worst_ms = ms
			worst_sections = sections
		var awake := 0
		for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
			var b := node as VoxelBody
			if not b.freeze and not b.sleeping and b.global_position.distance_to(SPOT) < 3.0:
				awake += 1
		awake_max = maxi(awake_max, awake)
		if f % 120 == 0 and is_instance_valid(machine):
			print("STRIP t %.0f s: machine exact %s, %d shapes, %d cans seated" % [t, machine.is_collision_detailed(),
					machine.get_shape_owners().size(), contents.get_items().size() if is_instance_valid(contents) else -1])
		var section_ms := 0.0
		for s: StringName in sections:
			section_ms += sections[s][0] / 1000.0
		steps_log.append([ms, _scripts_usec / 1000.0, _engine_usec / 1000.0, awake, f])
		engine_total += _engine_usec / 1000.0
		scripts_total += _scripts_usec / 1000.0
	Input.action_release(InputActions.TORCH)
	VoxelProfile.enabled = false
	steps_log.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	print("STRIP average per step: scripts %.2f ms, engine physics step %.2f ms" % [scripts_total / steps, engine_total / steps])
	for row: Array in steps_log.slice(0, 5):
		print("STRIP slow step %d: %.2f ms; scripts %.2f ms, engine physics %.2f ms (previous step's), %d awake here" % [
				row[4], row[0], row[1], row[2], row[3]])
	print("STRIP afterwards: %d cans still seated, machine %d of %d voxels left" % [
			contents.get_items().size() if is_instance_valid(contents) else -1, machine.solid_count if is_instance_valid(machine) else 0,
			preset.get_template(0).solid_count if preset.has_method("get_template") else 0])
	var sorted := frames.duplicate()
	sorted.sort()
	var sum := 0.0
	for ms in frames:
		sum += ms
	var over := 0
	for ms in frames:
		if ms > 16.7:
			over += 1
	print("STRIP %d steps: average %.2f ms, p95 %.2f, worst %.2f, %d over 16.7 ms; up to %d awake bodies at the machine" % [
			frames.size(), sum / frames.size(), sorted[int(frames.size() * 0.95)], worst_ms, over, awake_max])
	var keys := totals.keys()
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return totals[a] > totals[b])
	var line := ""
	for k: StringName in keys.slice(0, 14):
		line += "%s %.2f  " % [k, totals[k] / 1000.0 / frames.size()]
	print("STRIP per step (ms): " + line)
	var worst_line := ""
	var wkeys := worst_sections.keys()
	wkeys.sort_custom(func(a: StringName, b: StringName) -> bool: return worst_sections[a][0] > worst_sections[b][0])
	for k: StringName in wkeys.slice(0, 10):
		worst_line += "%s %.2f (%d)  " % [k, worst_sections[k][0] / 1000.0, worst_sections[k][1]]
	print("STRIP worst step: " + worst_line)
	get_tree().quit()
