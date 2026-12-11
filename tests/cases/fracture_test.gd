extends TestCase
## Cuts the anchored shipping container in half lengthwise, one carve per frame, then cuts into
## the falling half while it is still being prepared. Checks that no voxel goes missing and
## reports the worst per-frame cost.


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
