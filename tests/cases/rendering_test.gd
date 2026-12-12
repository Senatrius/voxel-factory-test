extends TestCase
## Rendering: meshes merge by shape (colours come from textures), bodies draw in render groups
## (one mesh for small and medium bodies), hot chunks draw on their own with their heat
## material and rejoin their group when cold, pieces read their source's colour textures at
## their own offset, and small bodies swap to a box further away and then disappear.


func _triangles(body: VoxelBody) -> int:
	var total := 0
	for instance in body.get_mesh_instances():
		@warning_ignore("integer_division")
		total += instance.mesh.surface_get_array_len(0) / 3
	return total


func _overrides(body: VoxelBody) -> int:
	return body.get_mesh_instances().filter(func(i: MeshInstance3D) -> bool: return i.material_override != null).size()


func run() -> void:
	await load_level()
	var container := level.get_node("Container") as VoxelBody
	await frames(5)
	var chunks := container.get_solid_chunks().size()
	var instances := container.get_mesh_instances().size()
	var triangles := _triangles(container)
	note("container: %d chunks drawn as %d meshes, %d triangles" % [chunks, instances, triangles])
	check(instances * 3 < chunks, "a big body draws its chunks in groups")
	check(triangles < 20000, "weathering does not split its faces (%d triangles)" % triangles)

	var locker := spawn("res://data/props/locker.tres", Vector3(6.0, 0.02, -6.0))
	await frames(5)
	check(locker.get_mesh_instances().size() == 1,
			"a medium body draws as one mesh (%d chunks)" % locker.get_solid_chunks().size())
	var hinge := locker.get_node("Hinge") as HingedDoor
	hinge.wake()
	var door := hinge.door
	check(door.colors == locker.colors and door.color_offset != Vector3i.ZERO,
			"a piece reads its source's colour texture at its own offset")

	# Heat a spot without melting it: that chunk draws on its own, glowing.
	var saved_rate := VoxelHeatField.cooling_rate
	VoxelHeatField.cooling_rate = 6.0
	var cell := Vector3i(0, 40, 50)
	while container.grid.get_cell(cell) == VoxelGrid.EMPTY and cell.x < container.grid.size.x:
		cell.x += 1
	var spot := container.to_global((Vector3(cell) + Vector3.ONE * 0.5) * container.voxel_size)
	container.apply_heat_sphere(spot, 0.08, 0.5)
	await frames(2)
	check(_overrides(container) >= 1, "a hot chunk of a grouped body draws on its own with its heat material")
	check(absi(_triangles(container) - triangles) == 0, "and nothing is drawn twice or lost (%d triangles)" % _triangles(container))
	var waited := 0
	while container.heat.is_hot() and waited < 300:
		await frames(1)
		waited += 1
	VoxelHeatField.cooling_rate = saved_rate
	await frames(2)
	check(_overrides(container) == 0 and container.get_mesh_instances().size() == instances,
			"once cold it rejoins its group")

	# Distance detail: a tin can swaps to a box a few metres out and is gone further away; it
	# casts no shadow as a box. The container is too big for any of it.
	var can := spawn("res://data/props/tin_can.tres", Vector3(6.0, 0.02, -8.0))
	await frames(5)
	var ranges := can.get_lod_ranges()
	var mesh := can.get_mesh_instances()[0]
	var box := can.get_node_or_null("Impostor") as MeshInstance3D
	note("tin can: voxels to %.1f m, box to %.1f m" % [ranges.x, ranges.y])
	check(box != null and mesh.visibility_range_end == ranges.x and box.visibility_range_begin == ranges.x \
			and box.visibility_range_end == ranges.y and ranges.y > ranges.x,
			"a small body swaps to a box further out, then disappears")
	check(box != null and box.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"the box casts no shadow")
	check(container.get_lod_ranges() == Vector2.ZERO and container.get_node_or_null("Impostor") == null,
			"large bodies keep full detail")
