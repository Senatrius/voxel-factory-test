extends Node
## Stress test for cutting: drops a dozen mixed things (no explosives) in six stacks of two so
## they land on each other, checks the pile (asleep, stuck in each other, fallen through, flung),
## then melts all of it with a boosted torch (long range, high power, wide flame), aiming at
## random remaining voxels, and reports frame time and where it went (VoxelProfile sections).
##   godot --headless --fixed-fps 60 --path . res://tests/benchmarks/melt_stress.tscn
## --fixed-fps 60 runs unpaced, so frame time is the cost. Environment: MELT_POWER, MELT_RADIUS
## (voxels), MELT_DEPTH (m) override the boosted flame; MELT_SECONDS caps the melt (60).
## VOXEL_NATIVE=0 runs the voxel code in GDScript (VoxelNativeBridge) for a comparison.

const KINDS := ["fridge", "washing_machine", "vending_machine", "old_safe", "locker", "ac_unit",
	"oil_drum", "chemical_drum", "chest", "pc_case", "small_crate", "shelving"]
const SPOT := Vector3(10.0, 0.0, -13.0)
## A thing counts as melted when no more voxels than this are left of it (crumbs: the time
## left is spent aiming at them, not melting).
const CRUMBS := 60

var bodies: Array[VoxelBody] = []
var level: Node
## Physics callbacks of all scripts this frame: from the first (Marker first) to the last.
var _first_start := 0
var _callbacks_usec := 0


class Marker extends Node:
	var bench: Node
	var last := false
	func _physics_process(_delta: float) -> void:
		if last:
			bench._callbacks_usec = Time.get_ticks_usec() - bench._first_start
		else:
			bench._first_start = Time.get_ticks_usec()


func _ready() -> void:
	ContainerContents.records_enabled = false
	for k in 2:
		var marker := Marker.new()
		marker.bench = self
		marker.last = k == 1
		marker.process_physics_priority = 100000 if marker.last else -100000
		add_child(marker)
	seed(4321)
	level = load("res://tests/levels/test_yard.tscn").instantiate()
	add_child(level)
	for i in 30:
		await get_tree().physics_frame
	var player := get_tree().get_first_node_in_group(Player.GROUP) as Player
	player.global_position = Vector3(0, 0.05, 18)
	var cycle := DayNightCycle.find(get_tree())
	if cycle != null:
		cycle.running = false
	for b in get_tree().get_nodes_in_group(VoxelBody.GROUP):
		if not (b as VoxelBody).freeze and (b as VoxelBody).global_position.distance_to(SPOT) < 5.0:
			b.queue_free()
	await get_tree().physics_frame

	# Six stacks of two, 1.5 m apart; the top one starts 0.3 m above the bottom one's reach.
	var t0 := Time.get_ticks_usec()
	for i in KINDS.size():
		var preset: VoxelBodyPreset = load("res://data/props/%s.tres" % KINDS[i])
		var body := preset.create_body()
		var e := body.get_extent()
		var stack := i % 6
		@warning_ignore("integer_division")
		var level_in_stack := i / 6
		var basis := Basis.from_euler(Vector3(randf_range(-0.3, 0.3), randf() * TAU, randf_range(-0.3, 0.3)))
		var height := 0.3 + e.length() * 0.5 + level_in_stack * 2.4
		@warning_ignore("integer_division")
		var at := SPOT + Vector3((stack % 3 - 1) * 1.5, height, (stack / 3) * 1.5 - 0.75)
		preset.place(body, level, Transform3D(basis, at - basis * (e * 0.5)), VoxelBodyPreset.Pivot.MIN_CORNER)
		bodies.append(body)
	var spawn_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var voxels := 0
	for b in bodies:
		voxels += b.solid_count
	print("SPAWN %d things, %d voxels, %.0f ms" % [bodies.size(), voxels, spawn_ms])

	await _watch_drop()
	await _melt(player)
	get_tree().quit()


func _watch_drop() -> void:
	var frames := PackedFloat32Array()
	var last := Time.get_ticks_usec()
	var top_speed := 0.0
	var last_motion := 0.0
	for f in 8 * 60:
		await get_tree().physics_frame
		var now := Time.get_ticks_usec()
		frames.append((now - last) / 1000.0)
		last = now
		var moving := false
		for b in bodies:
			if is_instance_valid(b):
				top_speed = maxf(top_speed, b.linear_velocity.length())
				if not b.sleeping and b.linear_velocity.length() > 0.01:
					moving = true
		if moving:
			last_motion = f / 60.0
	var awake := 0
	var fell := 0
	var flung := 0
	var tilted := []
	for b in bodies:
		if not is_instance_valid(b):
			continue
		if not b.sleeping and b.linear_velocity.length() > 0.01:
			awake += 1
		if b.global_position.y < -0.3:
			fell += 1
		if Vector2(b.global_position.x - SPOT.x, b.global_position.z - SPOT.z).length() > 6.0:
			flung += 1
	var stuck := _stuck()
	print("DROP frame avg %.2f ms, worst %.2f ms; last motion %.1f s, moving at 8 s: %d; top speed %.1f m/s" % [_avg(frames), _max(frames), last_motion, awake, top_speed])
	print("DROP stuck (voxels inside another, > 3%%): %d, worst %.0f%%; fell through: %d; flung > 6 m: %d" % [stuck[0], stuck[1] * 100.0, fell, flung])


func _melt(player: Player) -> void:
	var torch := player.torch
	torch.heat_rate = float(OS.get_environment("MELT_POWER")) if OS.get_environment("MELT_POWER") != "" else 120.0
	torch.heat_radius_voxels = float(OS.get_environment("MELT_RADIUS")) if OS.get_environment("MELT_RADIUS") != "" else 7.0
	torch.heat_spread_voxels = torch.heat_radius_voxels * 0.5
	torch.flame_depth = float(OS.get_environment("MELT_DEPTH")) if OS.get_environment("MELT_DEPTH") != "" else 0.3
	torch.max_range = 10.0
	torch._apply_upgrades(&"")
	var cap := float(OS.get_environment("MELT_SECONDS")) if OS.get_environment("MELT_SECONDS") != "" else 60.0
	print("MELT torch: heat rate %.0f/s, radius %.1f voxels, depth %.2f m, range %.0f m" % [torch.heat_rate, torch.heat_radius_voxels, torch.flame_depth, torch.max_range])

	VoxelProfile.enabled = true
	VoxelProfile.take()
	var piece_sizes := PackedInt32Array()
	var born := {}
	var reported := {}
	var last_v := {}
	var last_w := {}
	var spin_ups := 0
	var on_added := func(node: Node) -> void:
		if node is VoxelBody and (node as VoxelBody).solid_count > 0:
			piece_sizes.append((node as VoxelBody).solid_count)
			bodies.append(node as VoxelBody)
			born[node.get_instance_id()] = Engine.get_physics_frames()
	get_tree().node_added.connect(on_added)
	var awake_sum := 0
	var callbacks := PackedFloat32Array()
	var start_voxels := _arena_voxels()
	var frames := PackedFloat32Array()
	var totals := {}
	var worst := {}
	var worst_frame := 0.0
	var worst_frame_sections := {}
	var max_bodies := 0
	var target: VoxelBody = null
	var aim := Vector3.ZERO
	# One thing at a time, with its pieces, nearest first: per-item times.
	var queue: Array = KINDS.duplicate()
	var kind := ""
	var kind_started := 0.0
	var item_times := []
	var lowest := INF
	var fastest := 0.0
	var last := Time.get_ticks_usec()
	var f := 0
	Input.action_press(InputActions.TORCH)
	while f < cap * 60:
		# Aim at a random solid voxel of the current thing's biggest piece, from 4 m away.
		if kind == "" or _kind_voxels(kind) <= CRUMBS or _biggest(kind) == null:
			if kind != "":
				item_times.append("%s %.1f" % [kind, f / 60.0 - kind_started])
			kind = ""
			while not queue.is_empty() and kind == "":
				var next: String = queue.pop_front()
				if _kind_voxels(next) > 0 and _biggest(next) != null:
					kind = next
			if kind == "":
				break
			kind_started = f / 60.0
			target = null
		if target == null or not is_instance_valid(target) or target.solid_count == 0 or f % 6 == 0:
			target = _biggest(kind)
			aim = _random_voxel(target)
			_place_player(player, aim)
		player.head.look_at(aim)
		await get_tree().physics_frame
		var now := Time.get_ticks_usec()
		var ms := (now - last) / 1000.0
		last = now
		frames.append(ms)
		callbacks.append(_callbacks_usec / 1000.0)
		var sections := VoxelProfile.take()
		for s: StringName in sections:
			var usec: int = sections[s][0]
			totals[s] = totals.get(s, 0) + usec
			worst[s] = maxi(worst.get(s, 0), usec)
		if ms > worst_frame:
			worst_frame = ms
			worst_frame_sections = sections
		var arena := _arena_bodies()
		max_bodies = maxi(max_bodies, arena.size())
		for b in arena:
			if not b.sleeping:
				awake_sum += 1
			# Where its voxels are (a melted-down piece keeps the grid of the piece it was).
			var com_y := (b.global_transform * b.center_of_mass).y
			lowest = minf(lowest, com_y)
			if com_y < -0.05 and not reported.has(-b.get_instance_id()):
				reported[-b.get_instance_id()] = true
				print("MELT   under the floor: %s %d voxels, centre of mass y %.2f, velocity %s, spin %.1f, %d frames old, exact %s, frame %d, ccd %s" % [b.get_display_name(), b.solid_count, com_y, str(b.linear_velocity), b.angular_velocity.length(), Engine.get_physics_frames() - born.get(b.get_instance_id(), 0), str(b.is_collision_detailed()), f, str(b.continuous_cd)])
			fastest = maxf(fastest, b.linear_velocity.length())
			var id := b.get_instance_id()
			var before: Vector3 = last_v.get(id, b.linear_velocity)
			var kick := (b.linear_velocity - before).length()
			last_v[id] = b.linear_velocity
			var prev_w: Vector3 = last_w.get(id, b.angular_velocity)
			if (b.angular_velocity - prev_w).length() > 20.0:
				spin_ups += 1
			# Sped up (not stopped by landing), by more than gravity gives.
			if kick > 3.0 and b.linear_velocity.length() > before.length() + 2.0:
				print("MELT   kick: %s %d voxels, velocity changed by %.1f m/s in one frame (now %.1f, up %.1f), exact %s, frame %d; touching: %s" % [b.get_display_name(), b.solid_count, kick, b.linear_velocity.length(), b.linear_velocity.y, str(b.is_collision_detailed()), f, _touching(b)])
			last_w[id] = b.angular_velocity
			if b.linear_velocity.length() > 8.0 and not reported.has(b.get_instance_id()):
				reported[b.get_instance_id()] = true
				var age: int = Engine.get_physics_frames() - born.get(b.get_instance_id(), 0)
				print("MELT   fast: %s %d voxels at %.1f m/s (spin %.1f), %d frames after it broke off, exact %s, held %s, extent %s" % [b.get_display_name(), b.solid_count, b.linear_velocity.length(), b.angular_velocity.length(), age, str(b.is_collision_detailed()), str(b.hand_driven), str(b.get_extent())])
		if f % 300 == 0:
			print("MELT   t %.0f s: %s, target %s voxels, torch hint '%s', power %.2f, player at %s" % [f / 60.0, kind,
					str(target.solid_count) if is_instance_valid(target) else "-", torch.hint, torch.power, str(player.global_position)])
		f += 1
	Input.action_release(InputActions.TORCH)
	VoxelProfile.enabled = false
	get_tree().node_added.disconnect(on_added)
	var buckets := [8, 16, 32, 64, 128, 512, 1 << 30]
	var hist := PackedInt32Array()
	hist.resize(buckets.size())
	for s in piece_sizes:
		for k in buckets.size():
			if s < buckets[k]:
				hist[k] += 1
				break
	print("MELT pieces broken off: %d (voxels: <16 %d, <32 %d, <64 %d, <128 %d, <512 %d, more %d); awake bodies avg %.1f" % [piece_sizes.size(), hist[1], hist[2], hist[3], hist[4], hist[5], hist[6], awake_sum / maxf(f, 1.0)])
	var seconds := f / 60.0
	var melted := start_voxels - _arena_voxels()
	print("MELT %d of %d voxels gone in %.1f s (%.0f voxels/s); bodies in the arena at most %d; slag beads %d" % [melted, start_voxels, seconds, melted / maxf(seconds, 0.01), max_bodies, _slag_count()])
	print("MELT seconds per thing (with its pieces): %s" % ", ".join(item_times))
	var fell := 0
	var flung := 0
	for vb in bodies:
		if not is_instance_valid(vb) or vb.is_queued_for_deletion():
			continue
		if (vb.global_transform * vb.center_of_mass).y < -0.05:
			fell += 1
			print("MELT   fell: %s %d voxels, centre of mass %s, velocity %s, frozen %s" % [vb.get_display_name(), vb.solid_count, str(vb.global_transform * vb.center_of_mass), str(vb.linear_velocity), str(vb.freeze)])
		elif Vector2(vb.global_position.x - SPOT.x, vb.global_position.z - SPOT.z).length() > 12.0:
			flung += 1
			print("MELT   flung: %s %d voxels at %s" % [vb.get_display_name(), vb.solid_count, str(vb.global_position)])
	print("MELT physics during the melt: lowest voxel centre of mass %.3f m, fastest piece %.1f m/s; fell through the floor %d, flung > 12 m %d; sudden spin-ups (> 20 rad/s in a frame) %d" % [lowest, fastest, fell, flung, spin_ups])
	print("MELT of which all scripts' physics callbacks avg %.2f ms; physics step and the rest avg %.2f ms" % [_avg(callbacks), _avg(frames) - _avg(callbacks)])
	print("MELT frame avg %.2f ms, p95 %.2f ms, worst %.2f ms, over 16.7 ms: %d of %d" % [_avg(frames), _pct(frames, 0.95), _max(frames), _over(frames, 16.7), frames.size()])
	var names := totals.keys()
	names.sort_custom(func(a, b): return totals[a] > totals[b])
	for s: StringName in names:
		print("MELT   %-24s avg %6.2f ms/frame, worst %6.2f ms" % [s, totals[s] / 1000.0 / maxf(frames.size(), 1.0), worst[s] / 1000.0])
	var w := []
	for s: StringName in worst_frame_sections:
		w.append("%s %.1f" % [s, worst_frame_sections[s][0] / 1000.0])
	print("MELT worst frame %.1f ms: %s" % [worst_frame, ", ".join(w)])


## Puts the player 4-7 m from `aim`, on the outer side, where their capsule overlaps nothing:
## teleporting a character into debris shoves it out at up to 10 m/s (the character does not
## yield), which a walking player never does.
func _place_player(player: Player, aim: Vector3) -> void:
	var to_aim := aim - SPOT
	var side := Vector3(to_aim.x, 0.0, to_aim.z).normalized() if Vector2(to_aim.x, to_aim.z).length() > 0.3 else Vector3.BACK
	var shape_node := player.get_node("CollisionShape3D") as CollisionShape3D
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = shape_node.shape
	params.collision_mask = PhysicsLayers.WORLD
	params.exclude = [player.get_rid()]
	var space := player.get_world_3d().direct_space_state
	for distance: float in [4.0, 5.0, 6.0, 7.0]:
		for turn: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6]:
			var at := Vector3(aim.x, 0.05, aim.z) + side.rotated(Vector3.UP, turn) * distance
			params.transform = Transform3D(Basis.IDENTITY, at + shape_node.position)
			if space.intersect_shape(params, 1).is_empty():
				player.global_position = at
				player.velocity = Vector3.ZERO
				return


## What overlaps b's box (grown 3 cm): name, and whether frozen (seated) or held.
func _touching(b: VoxelBody) -> String:
	var box := (b.global_transform * AABB(Vector3.ZERO, b.get_extent())).grow(0.03)
	var out := []
	for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
		var o := node as VoxelBody
		if o == b or not box.intersects(o.global_transform * AABB(Vector3.ZERO, o.get_extent())):
			continue
		var state := "frozen" if o.freeze else ("seated" if ContainerContents.is_attached(o) else "loose")
		out.append("%s(%d, %s, %.1f m/s)" % [o.get_display_name(), o.solid_count, state, o.linear_velocity.length()])
	return ", ".join(out.slice(0, 6))


func _arena_bodies() -> Array[VoxelBody]:
	var out: Array[VoxelBody] = []
	for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
		var b := node as VoxelBody
		if b.preset != null and b.preset.resource_path.get_file().get_basename() in KINDS \
				and b.global_position.distance_to(SPOT) < 12.0 and not b.is_queued_for_deletion():
			out.append(b)
	return out


func _arena_voxels() -> int:
	var n := 0
	for b in _arena_bodies():
		n += b.solid_count
	return n


func _kind_voxels(kind: String) -> int:
	var n := 0
	for b in _arena_bodies():
		if b.preset.resource_path.get_file().get_basename() == kind:
			n += b.solid_count
	return n


func _biggest(kind: String) -> VoxelBody:
	var best: VoxelBody = null
	for b in _arena_bodies():
		if b.preset.resource_path.get_file().get_basename() != kind:
			continue
		if b.global_position.y > -1.0 and (best == null or b.solid_count > best.solid_count):
			best = b
	return best


## A random solid voxel's centre (world), found by sampling.
func _random_voxel(b: VoxelBody) -> Vector3:
	var size := b.grid.size
	for i in 200:
		var p := Vector3i(randi() % size.x, randi() % size.y, randi() % size.z)
		if b.grid.get_cell(p) != VoxelGrid.EMPTY:
			return b.to_global((Vector3(p) + Vector3.ONE * 0.5) * b.voxel_size)
	return b.global_transform * b.center_of_mass


func _slag_count() -> int:
	var n := 0
	for node in get_tree().get_nodes_in_group(&"slag_beads"):
		n += node.get("_pos").size() if node.get("_pos") != null else 0
	return n


## Bodies with more than 3% of their voxels inside another body's solid voxels (sampled).
func _stuck() -> Array:
	var count := 0
	var worst_share := 0.0
	for i in bodies.size():
		var b := bodies[i]
		if not is_instance_valid(b):
			continue
		var box := b.global_transform * AABB(Vector3.ZERO, b.get_extent())
		var samples := _samples(b, 400)
		var inside := 0
		for j in bodies.size():
			var o := bodies[j]
			if i == j or not is_instance_valid(o) or not box.intersects(o.global_transform * AABB(Vector3.ZERO, o.get_extent())):
				continue
			var to_o := o.global_transform.affine_inverse() * b.global_transform
			for s in samples:
				if o.grid.get_cell(Vector3i(((to_o * s) / o.voxel_size).floor())) != VoxelGrid.EMPTY:
					inside += 1
		var share := float(inside) / maxf(samples.size(), 1.0)
		worst_share = maxf(worst_share, share)
		if share > 0.03:
			count += 1
			print("DROP   stuck: %s (%.0f%% of its voxels inside others)" % [b.get_display_name(), share * 100.0])
	return [count, worst_share]


func _samples(b: VoxelBody, n: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	var size := b.grid.size
	var step := maxi(1, int(pow(float(b.solid_count) / n, 1.0 / 3.0)))
	for x in range(0, size.x, step):
		for y in range(0, size.y, step):
			for z in range(0, size.z, step):
				if b.grid.get_cell(Vector3i(x, y, z)) != VoxelGrid.EMPTY:
					out.append((Vector3(x, y, z) + Vector3.ONE * 0.5) * b.voxel_size)
	return out


func _avg(a: PackedFloat32Array) -> float:
	var s := 0.0
	for v in a:
		s += v
	return s / maxf(a.size(), 1.0)


func _max(a: PackedFloat32Array) -> float:
	var m := 0.0
	for v in a:
		m = maxf(m, v)
	return m


func _pct(a: PackedFloat32Array, q: float) -> float:
	if a.is_empty():
		return 0.0
	var s := a.duplicate()
	s.sort()
	return s[mini(int(s.size() * q), s.size() - 1)]


func _over(a: PackedFloat32Array, t: float) -> int:
	var n := 0
	for v in a:
		if v > t:
			n += 1
	return n
