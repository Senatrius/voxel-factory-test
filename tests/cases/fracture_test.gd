extends TestCase
## Cuts the anchored shipping container in half lengthwise, one carve per frame, then cuts into
## the falling half while it is still being prepared. Checks that no voxel goes missing and
## reports the worst per-frame cost. Then cuts oil drums in half: the pieces come to rest and
## sleep, without jittering (a smaller physics penetration slop once made them jitter for
## seconds).


func run() -> void:
	await load_level()
	var container := level.get_node("Container") as VoxelBody
	var initial := 0
	for body in bodies():
		initial += body.solid_count
	var extent := container.get_extent()
	var points: Array[Vector3] = []
	var z := 0.0
	while z <= extent.z:
		for depth in [0.0, 0.05, 0.1, 0.15]:
			points.append(Vector3(depth, 1.2, z))
			points.append(Vector3(extent.x - depth, 1.2, z))
		z += 0.025
	var x := 0.0
	while x <= extent.x:
		for depth in [0.0, 0.05, 0.1, 0.15, 0.2, 0.25]:
			points.append(Vector3(x, 1.2, depth))
			points.append(Vector3(x, 1.2, extent.z - depth))
		x += 0.025
	var carved := 0
	var worst := 0.0
	for p in points:
		var t := Time.get_ticks_usec()
		carved += container.carve_sphere(container.to_global(p), 0.04)
		worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
		await frames(1)
	for i in 12:
		carved += container.carve_sphere(container.to_global(Vector3(1.2, 2.0 + i * 0.01, 2.0 + i * 0.05)), 0.05)
		await frames(1)
	var waited := 0
	while container.is_fracturing() and waited < 600:
		await frames(1)
		waited += 1
	await frames(60)
	var total := 0
	var pieces := 0
	for body in bodies():
		total += body.solid_count
		if body.preset == container.preset and body != container:
			pieces += 1
	note("%d carves, worst carve %.1f ms, peak background %.1f ms" % [
			points.size() + 12, worst, VoxelStats.peak_background_usec / 1000.0])
	note("voxels: initial %d, carved %d, in bodies %d, became slag %d" % [initial, carved, total, initial - carved - total])
	check(pieces >= 1, "the roof half came off as a piece")
	check(initial - carved - total >= 0 and initial - carved - total < 200, "no voxels lost beyond tiny slag")
	check(inconsistent_bodies() == 0, "bookkeeping consistent in every body")
	await cut_drums_settle()


## Six drums cut through at mid height: every piece is still and asleep within 2.5 s, and none
## of them jitters in place after the first 2 s.
func cut_drums_settle() -> void:
	var preset: VoxelBodyPreset = load("res://data/props/oil_drum.tres")
	var drums: Array[VoxelBody] = []
	for k in 6:
		drums.append(preset.spawn(level, Transform3D(Basis(Vector3.UP, k * 0.5), Vector3(-15.0 + k * 1.5, 0.02, -8.0))))
	await frames(30)
	for drum in drums:
		var e := drum.get_extent()
		for a in 36:
			var angle := a * TAU / 36.0
			var p := Vector3(e.x * 0.5 + cos(angle) * e.x * 0.5, e.y * (0.45 + 0.1 * (a % 2)), e.z * 0.5 + sin(angle) * e.z * 0.5)
			drum.carve_sphere(drum.to_global(p), 0.05)
	var asleep_at := -1.0
	var jitter := 0
	for i in 6 * 60:
		await frames(1)
		var awake := 0
		for body in bodies():
			if body.preset == preset and not body.freeze and not body.sleeping:
				awake += 1
				var speed := body.linear_velocity.length()
				if i > 120 and speed > 0.005 and speed < 0.2:
					jitter += 1
		if awake == 0 and asleep_at < 0.0:
			asleep_at = i / 60.0
		elif awake > 0:
			asleep_at = -1.0
	note("cut drums: all pieces asleep from %s, jittering body-frames after 2 s: %d" % [("%.1f s" % asleep_at) if asleep_at >= 0.0 else "never", jitter])
	check(asleep_at >= 0.0 and asleep_at < 2.5 and jitter == 0, "cut drum pieces come to rest without jittering")
	for body in bodies():
		if body.preset == preset:
			body.queue_free()
	await frames(2)

