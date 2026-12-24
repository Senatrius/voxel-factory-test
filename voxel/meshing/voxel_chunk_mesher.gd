@tool
class_name VoxelChunkMesher
extends RefCounted
## Greedy mesher for one chunk of a VoxelGrid.
##
## Faces are culled against the whole grid, so chunk borders produce no hidden faces.
## Output vertices are in voxel units; the owning node scales them by voxel_size.
## Pass 1 walks the chunk once and records only visible faces into per-direction masks,
## so sparse chunks (sheet metal) cost little. Pass 2 greedily merges each touched layer.
##
## Faces merge by shape alone: colours come from textures in the shader (VoxelColors), so a
## weathered wall is a few big quads, not one per colour patch. The same triangles serve as
## the trimesh collision of frozen bodies.
##
## The output is a triangle soup (no index array), so meshes of several chunks can be joined
## with plain array appends (see VoxelBody's render groups).

const _AXES: Array[Vector3] = [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)]
## Every quad is grown by this much (in voxels) on each side within its plane. Merged quads
## meet smaller ones mid-edge (T-junctions), and rounding leaves hairline gaps there that let
## rays slip through trimesh collision and could show as sparkles. A tiny overlap closes them;
## it is far below a pixel. The shader keeps colour lookups inside the quad (CUSTOM0).
const QUAD_OVERLAP := 0.002
## Mesh format: CUSTOM0 holds each quad's centre as four floats.
const FORMAT := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT


## Returns Mesh.ARRAY_MAX-sized arrays (vertex, normal, custom0) ready for
## add_surface_from_arrays with FORMAT, or [] if nothing is visible.
static func build(grid: VoxelGrid, origin: Vector3i, extent: Vector3i) -> Array:
	var native := VoxelNativeBridge.get_native()
	if native != null:
		var parts: Array = native.mesh_chunk(grid.cells, grid.size, origin, extent, QUAD_OVERLAP)
		if parts.is_empty():
			return []
		var out := []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = parts[0]
		out[Mesh.ARRAY_NORMAL] = parts[1]
		out[Mesh.ARRAY_CUSTOM0] = parts[2]
		return out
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
	# with (d, u, v) = (axis, (axis + 1) % 3, (axis + 2) % 3). 1 = exposed face.
	var mask := PackedByteArray()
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
				if cells[idx] == 0:
					continue
				var gx := origin.x + lx
				# X axis: d = x, u = y, v = z -> layer lx, plane slot ly + lz * ey
				if gx + 1 >= sx or cells[idx + 1] == 0:
					mask[lx * ey * ez + lz * ey + ly] = 1
					layer_used[0 * 64 + lx] = 1
					any_face = true
				if gx == 0 or cells[idx - 1] == 0:
					mask[chunk_volume + lx * ey * ez + lz * ey + ly] = 1
					layer_used[1 * 64 + lx] = 1
					any_face = true
				# Y axis: d = y, u = z, v = x -> layer ly, slot lz + lx * ez
				if gy + 1 >= sy or cells[idx + stride_y] == 0:
					mask[2 * chunk_volume + ly * ez * ex + lx * ez + lz] = 1
					layer_used[2 * 64 + ly] = 1
					any_face = true
				if gy == 0 or cells[idx - stride_y] == 0:
					mask[3 * chunk_volume + ly * ez * ex + lx * ez + lz] = 1
					layer_used[3 * 64 + ly] = 1
					any_face = true
				# Z axis: d = z, u = x, v = y -> layer lz, slot lx + ly * ex
				if gz + 1 >= sz or cells[idx + stride_z] == 0:
					mask[4 * chunk_volume + lz * ex * ey + ly * ex + lx] = 1
					layer_used[4 * 64 + lz] = 1
					any_face = true
				if gz == 0 or cells[idx - stride_z] == 0:
					mask[5 * chunk_volume + lz * ex * ey + ly * ex + lx] = 1
					layer_used[5 * 64 + lz] = 1
					any_face = true

	if not any_face:
		return []

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var centers := PackedFloat32Array()
	var org := [origin.x, origin.y, origin.z]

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
					if mask[lb + vv * eu + uu] == 0:
						uu += 1
						continue

					var w := 1
					while uu + w < eu and mask[lb + vv * eu + uu + w] != 0:
						w += 1

					var h := 1
					var blocked := false
					while vv + h < ev:
						var r := lb + (vv + h) * eu + uu
						for k in w:
							if mask[r + k] == 0:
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
					var p1 := a + du
					var p2 := a + du + dv
					var p3 := a + dv
					# Godot treats clockwise as front-facing.
					vertices.append(a)
					if positive:
						vertices.append(p2)
						vertices.append(p1)
						vertices.append(a)
						vertices.append(p3)
						vertices.append(p2)
					else:
						vertices.append(p1)
						vertices.append(p2)
						vertices.append(a)
						vertices.append(p2)
						vertices.append(p3)
					var center := a + (du + dv) * 0.5
					for i in 6:
						normals.append(normal)
						centers.append(center.x)
						centers.append(center.y)
						centers.append(center.z)
						centers.append(0.0)

					uu += w

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_CUSTOM0] = centers
	return arrays


## One mesh of a whole grid, in voxel units and without a material; null if the grid is empty.
static func build_mesh(grid: VoxelGrid) -> ArrayMesh:
	const STEP := VoxelChunkLayout.SIZE
	var parts: Array[Array] = []
	for z in range(0, grid.size.z, STEP):
		for y in range(0, grid.size.y, STEP):
			for x in range(0, grid.size.x, STEP):
				var origin := Vector3i(x, y, z)
				var arrays := build(grid, origin, (grid.size - origin).min(Vector3i.ONE * STEP))
				if not arrays.is_empty():
					parts.append(arrays)
	var joined := join(parts)
	if joined.is_empty():
		return null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, joined, [], {}, FORMAT)
	return mesh


## Joins chunk meshes (as returned by build) into one, for drawing several chunks at once.
static func join(parts: Array[Array]) -> Array:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var centers := PackedFloat32Array()
	for arrays in parts:
		if arrays.is_empty():
			continue
		vertices.append_array(arrays[Mesh.ARRAY_VERTEX])
		normals.append_array(arrays[Mesh.ARRAY_NORMAL])
		centers.append_array(arrays[Mesh.ARRAY_CUSTOM0])
	if vertices.is_empty():
		return []
	var joined := []
	joined.resize(Mesh.ARRAY_MAX)
	joined[Mesh.ARRAY_VERTEX] = vertices
	joined[Mesh.ARRAY_NORMAL] = normals
	joined[Mesh.ARRAY_CUSTOM0] = centers
	return joined
