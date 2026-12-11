class_name VoxelChunkMesher
extends RefCounted
## Greedy mesher for one chunk of a VoxelGrid.
##
## Faces are culled against the whole grid, so chunk borders produce no hidden faces.
## Output vertices are in voxel units; the owning node scales them by voxel_size.
## Pass 1 walks the chunk once and records only visible faces into per-direction masks,
## so sparse chunks (sheet metal) cost little. Pass 2 greedily merges each touched layer.
## build() makes the render mesh (quads split where colours change); build_faces() makes the
## collision surface, merging by solidity alone, which for weathered objects is many times
## fewer triangles.

const _AXES: Array[Vector3] = [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)]
## Every quad is grown by this much (in voxels) on each side within its plane. Merged quads
## meet smaller ones mid-edge (T-junctions), and rounding leaves hairline gaps there that show
## as sparkling dots of whatever is behind, let light leak through shadow maps and let rays slip
## through trimesh collision. A tiny overlap closes them; it is far below a pixel.
const QUAD_OVERLAP := 0.002


## Returns Mesh.ARRAY_MAX-sized arrays ready for add_surface_from_arrays, or [] if nothing is visible.
static func build(grid: VoxelGrid, origin: Vector3i, extent: Vector3i, palette: PackedColorArray) -> Array:
	return _build(grid, origin, extent, palette, false, 1.0)


## Triangle soup of the chunk's surface for a ConcavePolygonShape3D, scaled by voxel_size, or an
## empty array if nothing is exposed. Colours are ignored, so quads merge as far as they can.
static func build_faces(grid: VoxelGrid, origin: Vector3i, extent: Vector3i, voxel_size: float) -> PackedVector3Array:
	var result: Array = _build(grid, origin, extent, PackedColorArray(), true, voxel_size)
	return result[0] if not result.is_empty() else PackedVector3Array()


## solid_only: merge regardless of colour and return [faces] (triangle soup scaled by scale)
## instead of mesh arrays.
static func _build(grid: VoxelGrid, origin: Vector3i, extent: Vector3i, palette: PackedColorArray,
		solid_only: bool, scale: float) -> Array:
	var cells := grid.cells
	var sx := grid.size.x
	var sy := grid.size.y
	var sz := grid.size.z
	var stride_y := grid.stride_y
	var stride_z := grid.stride_z
	var ex := extent.x
	var ey := extent.y
	var ez := extent.z
	var chunk_volume := ex * ey * ez

	# Direction order: 0 +X, 1 -X, 2 +Y, 3 -Y, 4 +Z, 5 -Z.
	# Mask for direction dir lives at dir * chunk_volume and is laid out [layer][v][u]
	# with (d, u, v) = (axis, (axis + 1) % 3, (axis + 2) % 3).
	var mask := PackedInt32Array()
	mask.resize(6 * chunk_volume)
	var layer_used := PackedByteArray()
	layer_used.resize(6 * 64)

	var ext := [ex, ey, ez]
	var any_face := false

	for lz in ez:
		var gz := origin.z + lz
		for ly in ey:
			var gy := origin.y + ly
			var row := origin.x + gy * stride_y + gz * stride_z
			for lx in ex:
				var idx := row + lx
				var c := cells[idx]
				if c == 0:
					continue
				if solid_only:
					c = 1
				var gx := origin.x + lx
				# X axis: d = x, u = y, v = z -> layer lx, plane slot ly + lz * ey
				if gx + 1 >= sx or cells[idx + 1] == 0:
					mask[lx * ey * ez + lz * ey + ly] = c
					layer_used[0 * 64 + lx] = 1
					any_face = true
				if gx == 0 or cells[idx - 1] == 0:
					mask[chunk_volume + lx * ey * ez + lz * ey + ly] = c
					layer_used[1 * 64 + lx] = 1
					any_face = true
				# Y axis: d = y, u = z, v = x -> layer ly, slot lz + lx * ez
				if gy + 1 >= sy or cells[idx + stride_y] == 0:
					mask[2 * chunk_volume + ly * ez * ex + lx * ez + lz] = c
					layer_used[2 * 64 + ly] = 1
					any_face = true
				if gy == 0 or cells[idx - stride_y] == 0:
					mask[3 * chunk_volume + ly * ez * ex + lx * ez + lz] = c
					layer_used[3 * 64 + ly] = 1
					any_face = true
				# Z axis: d = z, u = x, v = y -> layer lz, slot lx + ly * ex
				if gz + 1 >= sz or cells[idx + stride_z] == 0:
					mask[4 * chunk_volume + lz * ex * ey + ly * ex + lx] = c
					layer_used[4 * 64 + lz] = 1
					any_face = true
				if gz == 0 or cells[idx - stride_z] == 0:
					mask[5 * chunk_volume + lz * ex * ey + ly * ex + lx] = c
					layer_used[5 * 64 + lz] = 1
					any_face = true

	if not any_face:
		return []

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var faces := PackedVector3Array()
	var org := [origin.x, origin.y, origin.z]
	var palette_size := palette.size()

	for dir in 6:
		var d := dir >> 1
		var positive := (dir & 1) == 0
		var u := (d + 1) % 3
		var v := (d + 2) % 3
		var eu: int = ext[u]
		var ev: int = ext[v]
		var ed: int = ext[d]
		var plane_size := eu * ev
		var axis_d := _AXES[d]
		var axis_u := _AXES[u]
		var axis_v := _AXES[v]
		var normal := axis_d if positive else -axis_d
		var dir_base := dir * chunk_volume
		var od: int = org[d]
		var ou: int = org[u]
		var ov: int = org[v]

		for layer in ed:
			if layer_used[dir * 64 + layer] == 0:
				continue
			var lb := dir_base + layer * plane_size
			var plane := float(od + layer + (1 if positive else 0))

			for vv in ev:
				var uu := 0
				while uu < eu:
					var c := mask[lb + vv * eu + uu]
					if c == 0:
						uu += 1
						continue

					var w := 1
					while uu + w < eu and mask[lb + vv * eu + uu + w] == c:
						w += 1

					var h := 1
					var blocked := false
					while vv + h < ev:
						var r := lb + (vv + h) * eu + uu
						for k in w:
							if mask[r + k] != c:
								blocked = true
								break
						if blocked:
							break
						h += 1

					for hh in h:
						var r := lb + (vv + hh) * eu + uu
						for k in w:
							mask[r + k] = 0

					var a := axis_d * plane + axis_u * (float(ou + uu) - QUAD_OVERLAP) \
							+ axis_v * (float(ov + vv) - QUAD_OVERLAP)
					var du := axis_u * (float(w) + 2.0 * QUAD_OVERLAP)
					var dv := axis_v * (float(h) + 2.0 * QUAD_OVERLAP)
					if solid_only:
						var p0 := a * scale
						var p1 := (a + du) * scale
						var p2 := (a + du + dv) * scale
						var p3 := (a + dv) * scale
						# Same winding as the mesh: clockwise is front-facing.
						if positive:
							faces.append_array([p0, p2, p1, p0, p3, p2])
						else:
							faces.append_array([p0, p1, p2, p0, p2, p3])
						uu += w
						continue
					var first := vertices.size()
					vertices.append(a)
					vertices.append(a + du)
					vertices.append(a + du + dv)
					vertices.append(a + dv)
					var color := palette[c] if c < palette_size else Color.MAGENTA
					for i in 4:
						normals.append(normal)
						colors.append(color)
					# Godot treats clockwise as front-facing.
					if positive:
						indices.append_array([first, first + 2, first + 1, first, first + 3, first + 2])
					else:
						indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])

					uu += w

	if solid_only:
		return [faces]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays
