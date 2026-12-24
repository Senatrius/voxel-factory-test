@tool
class_name VoxelRaycast
extends RefCounted
## Ray queries that see voxel bodies' voxels, not their collision shapes.
##
## A moving voxel body collides as one simple shape (see VoxelBody.collision_detail), and paved or
## block collision fills holes: shapes made for physics, larger than the voxels. Tools must hit
## the voxels (an open drum's hull covers its opening, a hole you cut is still "solid" to the
## hull), so they trace the body's grid where a physics ray hits a voxel body. Collision then
## never has to change for a tool to aim, which kept bodies awake and changing shape under the
## player's crosshair.

## Bodies one query may pass through before giving up (a ray through a pile).
const MAX_BODIES := 8


## Like PhysicsDirectSpaceState3D.intersect_ray, but a voxel body counts only where the ray
## meets one of its solid voxels: the result's position and normal are that voxel face's, and
## "cell" is the voxel. A ray that meets a body's shape but none of its voxels goes on, and so
## does one meeting something else first inside a body's shape (a can inside an open drum).
## Other colliders are as the physics ray gives them. Empty when nothing is hit.
static func cast(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, mask: int,
		exclude: Array[RID] = [], collide_with_areas := false) -> Dictionary:
	var skip := exclude.duplicate()
	var best := {}
	var end := to
	for i in MAX_BODIES:
		var query := PhysicsRayQueryParameters3D.create(from, end, mask, skip)
		query.collide_with_areas = collide_with_areas
		var pr := VoxelProfile.begin()
		var hit := space.intersect_ray(query)
		VoxelProfile.end(&"ray.physics", pr)
		if hit.is_empty():
			return best
		var body := hit.collider as VoxelBody
		if body == null:
			# Exact as it is, and nearer than any voxel hit so far (the ray ended there).
			return hit
		skip.append(body.get_rid())
		pr = VoxelProfile.begin()
		var voxel := body.raycast_voxels(from, end)
		VoxelProfile.end(&"ray.grid_walk", pr)
		if voxel.is_empty():
			continue
		# Something else may still lie between, inside this body's shape: look again up to here.
		best = voxel
		best.collider = body
		best.collider_id = body.get_instance_id()
		best.rid = body.get_rid()
		best.shape = 0
		end = voxel.position
	return best


## Walks the grid cells along the segment a -> b (in cell units of the grid's local space) and
## returns the first solid one: {t (0..1 along the segment, where it enters the cell), cell,
## normal (the face entered, local)}. Empty when the segment meets no solid cell.
## Amanatides & Woo's traversal: one step per cell crossed.
static func trace_grid(grid: VoxelGrid, a: Vector3, b: Vector3) -> Dictionary:
	var native := VoxelNativeBridge.get_native()
	if native != null:
		var hit: Array = native.trace_grid(grid.cells, grid.size, a, b)
		if hit.is_empty():
			return {}
		return {"t": hit[0], "cell": hit[1], "normal": hit[2]}
	var d := b - a
	var size := Vector3(grid.size)
	# Clip to the grid's box (slab method), noting the axis the segment enters through.
	var t_enter := 0.0
	var t_exit := 1.0
	var enter_axis := -1
	for axis in 3:
		if absf(d[axis]) < 1e-12:
			if a[axis] < 0.0 or a[axis] >= size[axis]:
				return {}
			continue
		var t0 := (0.0 - a[axis]) / d[axis]
		var t1 := (size[axis] - a[axis]) / d[axis]
		if t0 > t1:
			var swap := t0
			t0 = t1
			t1 = swap
		if t0 > t_enter:
			t_enter = t0
			enter_axis = axis
		t_exit = minf(t_exit, t1)
		if t_enter > t_exit:
			return {}

	var p := a + d * t_enter
	var cell := Vector3i(p.floor()).clamp(Vector3i.ZERO, grid.size - Vector3i.ONE)
	var step := Vector3i.ZERO
	var t_max := Vector3.INF
	var t_delta := Vector3.INF
	for axis in 3:
		if d[axis] > 0.0:
			step[axis] = 1
			t_delta[axis] = 1.0 / d[axis]
			t_max[axis] = t_enter + (float(cell[axis] + 1) - p[axis]) / d[axis]
		elif d[axis] < 0.0:
			step[axis] = -1
			t_delta[axis] = -1.0 / d[axis]
			t_max[axis] = t_enter + (float(cell[axis]) - p[axis]) / d[axis]

	var t := t_enter
	var axis := enter_axis
	while true:
		if grid.get_cell(cell) != VoxelGrid.EMPTY:
			var normal := Vector3.ZERO
			if axis >= 0:
				normal[axis] = -float(step[axis]) if step[axis] != 0 else -signf(d[axis])
			else:
				# Starts inside a solid cell: face the way back along the ray.
				normal = -d.normalized()
			return {"t": t, "cell": cell, "normal": normal}
		# Next cell: across the nearest face.
		if t_max.x <= t_max.y and t_max.x <= t_max.z:
			axis = 0
		elif t_max.y <= t_max.z:
			axis = 1
		else:
			axis = 2
		t = t_max[axis]
		if t > t_exit:
			return {}
		cell[axis] += step[axis]
		if cell[axis] < 0 or cell[axis] >= grid.size[axis]:
			return {}
		t_max[axis] += t_delta[axis]
	return {}
