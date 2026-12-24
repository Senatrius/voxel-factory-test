extends Node
## Benchmark: drops mixed objects (25 kinds, no explosives) in one spot, nine columns so nothing
## starts inside anything, and watches 20 s: frame time, collision shapes, contacts, settling,
## things stuck in each other (voxels inside another body's voxels), fallen through or flung.
##   godot --headless --fixed-fps 60 --path . res://tests/benchmarks/pile_drop.tscn
## Environment: BENCH_MODE = simple (default) | detailed (every moving body exact, the old way);
## BENCH_COUNT = number of objects (100); BENCH_RENDER = path prefix for a screenshot at the end
## (needs a display, e.g. xvfb-run). --fixed-fps 60 runs unpaced, so frame time is the cost.

const KINDS := ["oil_drum", "chemical_drum", "washing_machine", "ac_unit", "locker", "fridge", "microwave",
	"crt_tv", "pc_case", "small_crate", "pipe", "steel_plate", "steel_block", "tin_can", "radio", "toolbox",
	"cash_box", "scrap/rod", "scrap/flat_bar", "scrap/angle", "scrap/channel", "scrap/spring", "scrap/flange",
	"scrap/sheet_curve", "scrap/elbow"]
const SPOT := Vector3(10.0, 0.0, -13.0)
var COUNT := int(OS.get_environment("BENCH_COUNT")) if OS.get_environment("BENCH_COUNT") != "" else 100

var bodies: Array[VoxelBody] = []

func _ready() -> void:
	var mode := OS.get_environment("BENCH_MODE") if OS.get_environment("BENCH_MODE") != "" else "simple"
	VoxelBody.simple_collision_enabled = mode != "detailed"
	ContainerContents.records_enabled = false
	seed(1234)
	var level: Node = load("res://tests/levels/test_yard.tscn").instantiate()
	add_child(level)
	for i in 30: await get_tree().physics_frame
	var player := get_tree().get_first_node_in_group(Player.GROUP) as Player
	player.global_position = Vector3(0, 0.05, 18)
	var cycle := DayNightCycle.find(get_tree())
	if cycle != null:
		cycle.running = false
	var presets: Array[VoxelBodyPreset] = []
	for k: String in KINDS:
		presets.append(load("res://data/props/%s.tres" % k))
	# Nine columns 1.6 m apart over the spot; each object goes above the last in its column,
	# so nothing starts inside anything else.
	var t0 := Time.get_ticks_usec()
	var tops: Array[float] = []
	tops.resize(9)
	tops.fill(0.4)
	for i in COUNT:
		var p := presets[i % presets.size()]
		var slot := i % 9
		var basis := Basis.from_euler(Vector3(randf_range(-0.6, 0.6), randf() * TAU, randf_range(-0.6, 0.6)))
		var body := p.create_body()
		var e := body.get_extent()
		var reach := e.length()
		var at := SPOT + Vector3((slot % 3 - 1) * 1.6, tops[slot] + reach * 0.5, (slot / 3 - 1) * 1.6)
		# Centre the body on the spot it is given (its origin is a corner).
		p.place(body, level, Transform3D(basis, at - basis * (e * 0.5)), VoxelBodyPreset.Pivot.MIN_CORNER)
		bodies.append(body)
		tops[slot] += reach + 0.1
	var spawn_ms := (Time.get_ticks_usec() - t0) / 1000.0
	await get_tree().physics_frame
	var shapes := 0
	for b in bodies:
		for o in b.get_shape_owners():
			if not b.is_shape_owner_disabled(o):
				shapes += b.shape_owner_get_shape_count(o)
	# Watch 20 s.
	var fall := PackedFloat32Array()
	var max_speed := 0.0
	var all_asleep_at := -1.0
	var asleep_95_at := -1.0
	var last := Time.get_ticks_usec()
	var contacts := {}
	var last_motion := 0.0
	for f in 20 * 60:
		if f == 88 or f == 598:
			for b in bodies:
				if is_instance_valid(b):
					b.contact_monitor = true
					b.max_contacts_reported = 64
		await get_tree().physics_frame
		var now := Time.get_ticks_usec()
		fall.append((now - last) / 1000.0)
		last = now
		if f == 92 or f == 602:
			var total := 0
			for b in bodies:
				if is_instance_valid(b):
					total += b.get_contact_count()
					b.contact_monitor = false
			contacts[f] = total
		var awake := 0
		for b in bodies:
			if not is_instance_valid(b):
				continue
			max_speed = maxf(max_speed, b.linear_velocity.length())
			if not b.sleeping and b.linear_velocity.length() > 0.01:
				awake += 1
		if awake <= COUNT * 0.05 and asleep_95_at < 0.0:
			asleep_95_at = f / 60.0
		if awake > 0:
			last_motion = f / 60.0
		if awake == 0 and all_asleep_at < 0.0:
			all_asleep_at = f / 60.0
		elif awake > 0:
			all_asleep_at = -1.0
	var still_awake := 0
	var fell := 0
	var flung := 0
	for b in bodies:
		if not is_instance_valid(b):
			continue
		if not b.sleeping and b.linear_velocity.length() > 0.01:
			still_awake += 1
		if b.global_position.y < -0.3:
			fell += 1
		if Vector2(b.global_position.x - SPOT.x, b.global_position.z - SPOT.z).length() > 8.0:
			flung += 1
	var stuck := _stuck()
	var first := fall.slice(0, 6 * 60)
	var rest := fall.slice(15 * 60)
	print("MODE %s: spawn %.0f ms, %d collision shapes in use, column top %.1f m" % [mode, spawn_ms, shapes, _max(PackedFloat32Array(tops))])
	print("  frame time (unpaced), first 6 s: avg %.2f ms, worst %.2f ms, frames over 16.7 ms: %d of 360" % [_avg(first), _max(first), _over(first, 16.7)])
	print("  frame time, 15-20 s (settled): avg %.2f ms" % _avg(rest))
	print("  contacts reported: %d at 1.5 s (falling), %d at 10 s (settled)" % [contacts.get(92, -1), contacts.get(602, -1)])
	print("  last motion at %.1f s" % last_motion)
	print("  95%% asleep at %.1f s, all asleep at %.1f s, still moving at 20 s: %d" % [asleep_95_at, all_asleep_at, still_awake])
	print("  stuck (voxels inside another body, > 3%% of its voxels): %d bodies, worst %.0f%%; fell through: %d, flung > 8 m: %d, top speed %.1f m/s" % [stuck[0], stuck[1] * 100.0, fell, flung, max_speed])
	var render := OS.get_environment("BENCH_RENDER")
	if render != "":
		var cam := Camera3D.new()
		level.add_child(cam)
		cam.current = true
		cam.fov = 55
		cam.global_position = SPOT + Vector3(-3.2, 2.6, 3.2)
		cam.look_at(SPOT + Vector3(0, 0.5, 0))
		for i in 20: await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(render + "_%s.png" % mode)
	get_tree().quit()


## Bodies with more than 3% of their voxels inside another body's solid voxels (sampled).
func _stuck() -> Array:
	var count := 0
	var worst := 0.0
	var boxes: Array[AABB] = []
	for b in bodies:
		boxes.append(b.global_transform * AABB(Vector3.ZERO, b.get_extent()) if is_instance_valid(b) else AABB())
	for i in bodies.size():
		var b := bodies[i]
		if not is_instance_valid(b):
			continue
		var samples := _samples(b, 400)
		var inside := 0
		for j in bodies.size():
			if i == j or not is_instance_valid(bodies[j]) or not boxes[i].intersects(boxes[j]):
				continue
			var o := bodies[j]
			var to_o := o.global_transform.affine_inverse() * b.global_transform
			for s in samples:
				var cell := Vector3i(((to_o * s) / o.voxel_size).floor())
				if o.grid.get_cell(cell) != VoxelGrid.EMPTY:
					inside += 1
		var share := float(inside) / maxf(samples.size(), 1.0)
		worst = maxf(worst, share)
		if share > 0.03:
			count += 1
			print("    stuck: %s (%.0f%% of its voxels inside others)" % [b.get_display_name(), share * 100.0])
	return [count, worst]


## Up to n solid voxel centres of the body (local space).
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
	for v in a: s += v
	return s / maxf(a.size(), 1.0)

func _max(a: PackedFloat32Array) -> float:
	var m := 0.0
	for v in a: m = maxf(m, v)
	return m

func _over(a: PackedFloat32Array, t: float) -> int:
	var n := 0
	for v in a:
		if v > t: n += 1
	return n
