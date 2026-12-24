class_name VoxelShatter
extends RefCounted
## How brittle stuff (VoxelMaterial.brittle: concrete, glass, wood, ceramic) breaks under a blast:
## into chunks around scattered points, each cell going with the point nearest to it, with
## ragged edges. VoxelBody.shatter() turns the chunks into bodies of their own.

## How far (voxels) the edges between chunks wander.
const RAGGED := 2.5
## Tries at placing each chunk's point.
const TRIES := 12


## Solid cells whose centre lies within any of the spheres (xyz centre, w radius, in voxels), in
## order and each once.
static func cells_in_spheres(cells: PackedByteArray, size: Vector3i, spheres: PackedVector4Array) -> PackedInt32Array:
	var native := VoxelNativeBridge.get_native()
	if native != null:
		return native.cells_in_spheres(cells, size, spheres)
	var found: Dictionary[int, bool] = {}
	for s in spheres:
		var lo := Vector3i((Vector3(s.x, s.y, s.z) - Vector3.ONE * s.w).floor()).max(Vector3i.ZERO)
		var hi := Vector3i((Vector3(s.x, s.y, s.z) + Vector3.ONE * s.w).ceil()).min(size - Vector3i.ONE)
		var r2 := float(s.w) * float(s.w)
		for z in range(lo.z, hi.z + 1):
			var dz := float(z) + 0.5 - s.z
			for y in range(lo.y, hi.y + 1):
				var dy := float(y) + 0.5 - s.y
				for x in range(lo.x, hi.x + 1):
					var dx := float(x) + 0.5 - s.x
					var index := x + size.x * (y + size.y * z)
					if dx * dx + dy * dy + dz * dz <= r2 and cells[index] != VoxelGrid.EMPTY:
						found[index] = true
	var out := PackedInt32Array(found.keys())
	out.sort()
	return out


## Points to break around: brittle cells within `radius` voxels of `center`, about `spacing`
## apart there and up to twice that at the edge.
static func pick_sites(grid: VoxelGrid, brittle: PackedByteArray, center: Vector3, radius: float, spacing: float,
		most: int, rng: RandomNumberGenerator) -> PackedVector3Array:
	var sites := PackedVector3Array()
	var reach := AABB(Vector3.ZERO, Vector3(grid.size)).intersection(AABB(center - Vector3.ONE * radius, Vector3.ONE * radius * 2.0))
	for i in most * TRIES:
		if sites.size() >= most:
			break
		var at := reach.position + reach.size * Vector3(rng.randf(), rng.randf(), rng.randf())
		var distance := at.distance_to(center)
		var cell := Vector3i(at)
		if distance > radius or not grid.is_inside(cell) or grid.get_cell(cell) == VoxelGrid.EMPTY \
				or brittle[grid.materials[grid.index_of(cell)]] == 0:
			continue
		var gap := spacing * (1.0 + distance / radius)
		var crowded := false
		for other in sites:
			if other.distance_squared_to(at) < gap * gap:
				crowded = true
				break
		if not crowded:
			sites.append(at)
	return sites


## The chunks: lists of cells (grid indices), each connected; and last, the solid cells next to them
## that are in none. `brittle`: 256 flags by material slot. Only brittle cells within `radius` voxels
## of `center` are in a chunk.
static func chunks_of(cells: PackedByteArray, size: Vector3i, materials: PackedByteArray, brittle: PackedByteArray,
		center: Vector3, radius: float, sites: PackedVector3Array) -> Array:
	var native := VoxelNativeBridge.get_native()
	if native != null:
		return native.shatter(cells, size, materials, brittle, center, radius, sites, RAGGED)
	var lo := Vector3i((center - Vector3.ONE * radius).floor()).max(Vector3i.ZERO)
	var hi := Vector3i((center + Vector3.ONE * radius).ceil()).min(size - Vector3i.ONE)
	var label: Dictionary[int, int] = {}
	for z in range(lo.z, hi.z + 1):
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var index := x + size.x * (y + size.y * z)
				if cells[index] == VoxelGrid.EMPTY or brittle[materials[index]] == 0:
					continue
				# Where the cell counts as being: moved a little, in clumps of two.
				var h := ((x >> 1) * 73856093) ^ ((y >> 1) * 19349663) ^ ((z >> 1) * 83492791)
				var px := x + 0.5 + ((h & 255) / 255.0 - 0.5) * RAGGED
				var py := y + 0.5 + (((h >> 8) & 255) / 255.0 - 0.5) * RAGGED
				var pz := z + 0.5 + (((h >> 16) & 255) / 255.0 - 0.5) * RAGGED
				if (px - center.x) * (px - center.x) + (py - center.y) * (py - center.y) + (pz - center.z) * (pz - center.z) > radius * radius:
					continue
				var best := -1
				var best_distance := INF
				for i in sites.size():
					var s := sites[i]
					var d := (px - s.x) * (px - s.x) + (py - s.y) * (py - s.y) + (pz - s.z) * (pz - s.z)
					if d < best_distance:
						best_distance = d
						best = i
				if best >= 0:
					label[index] = best
	var out := []
	var border := PackedInt32Array()
	var steps: PackedInt32Array = [-1, 1, -size.x, size.x, -size.x * size.y, size.x * size.y]
	for start: int in label.keys():
		var mine: int = label[start]
		if mine < 0:
			continue
		var chunk := PackedInt32Array([start])
		label[start] = -1
		var head := 0
		while head < chunk.size():
			var index := chunk[head]
			head += 1
			var x := index % size.x
			@warning_ignore("integer_division")
			var y := (index / size.x) % size.y
			for k in 6:
				if (k == 0 and x == 0) or (k == 1 and x == size.x - 1) or (k == 2 and y == 0) or (k == 3 and y == size.y - 1):
					continue
				var next := index + steps[k]
				if next < 0 or next >= cells.size():
					continue
				if cells[next] != VoxelGrid.EMPTY and not label.has(next):
					border.append(next)
				if label.get(next, -1) == mine:
					label[next] = -1
					chunk.append(next)
		out.append(chunk)
	out.append(border)
	return out
