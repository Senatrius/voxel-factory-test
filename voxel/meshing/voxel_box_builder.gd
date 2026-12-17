class_name VoxelBoxBuilder
extends RefCounted
## Decomposes the solid cells of one chunk into axis-aligned boxes for collision.
## Greedy: grow along X, then Y, then Z. Not optimal, but fast and good enough for sheets and slabs.


## Returns a flat array of boxes as [min_a, size_a, min_b, size_b, ...] in grid coordinates.
static func build(grid: VoxelGrid, origin: Vector3i, extent: Vector3i) -> Array[Vector3i]:
	var native := VoxelNativeBridge.get_native()
	if native != null:
		var out: Array[Vector3i] = []
		out.assign(native.build_boxes(grid.cells, grid.size, origin, extent))
		return out
	var cells := grid.cells
	var stride_y := grid.stride_y
	var stride_z := grid.stride_z
	var ex := extent.x
	var ey := extent.y
	var ez := extent.z
	var used := PackedByteArray()
	used.resize(ex * ey * ez)
	var boxes: Array[Vector3i] = []
	var base := origin.x + origin.y * stride_y + origin.z * stride_z

	for lz in ez:
		for ly in ey:
			for lx in ex:
				var li := lx + ly * ex + lz * ex * ey
				if used[li] != 0:
					continue
				var gi := base + lx + ly * stride_y + lz * stride_z
				if cells[gi] == 0:
					continue

				var w := 1
				while lx + w < ex and used[li + w] == 0 and cells[gi + w] != 0:
					w += 1

				var h := 1
				while ly + h < ey:
					var ok := true
					for k in w:
						if used[li + h * ex + k] != 0 or cells[gi + h * stride_y + k] == 0:
							ok = false
							break
					if not ok:
						break
					h += 1

				var dpt := 1
				while lz + dpt < ez:
					var ok := true
					for j in h:
						for k in w:
							if used[li + dpt * ex * ey + j * ex + k] != 0 \
									or cells[gi + dpt * stride_z + j * stride_y + k] == 0:
								ok = false
								break
						if not ok:
							break
					if not ok:
						break
					dpt += 1

				for kz in dpt:
					for ky in h:
						var r := li + kz * ex * ey + ky * ex
						for kx in w:
							used[r + kx] = 1

				boxes.append(origin + Vector3i(lx, ly, lz))
				boxes.append(Vector3i(w, h, dpt))
	return boxes
