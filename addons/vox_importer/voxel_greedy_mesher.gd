@tool
class_name VoxelGreedyMesher
extends RefCounted

static func build_mesh(data: VoxelModelData, voxel_size: float = 1.0, centered: bool = false) -> ArrayMesh:
	var result := ArrayMesh.new()

	if data == null:
		push_error("VoxelGreedyMesher.build_mesh: data is null.")
		return result

	if voxel_size <= 0.0:
		push_error("VoxelGreedyMesher.build_mesh: voxel_size has to be be greater than zero.")
		return result

	var dims: Vector3i = data.size
	if dims.x <= 0 or dims.y <= 0 or dims.z <= 0:
		return result

	var occupancy := PackedInt32Array()
	occupancy.resize(dims.x * dims.y * dims.z)
	occupancy.fill(-1)

	for i in range(data.get_voxel_count()):
		var p: Vector3i = data.get_voxel_position(i)
		if not _is_inside(p, dims):
			continue

		var palette_index: int = data.get_palette_index(i)
		occupancy[_linear_index(p, dims)] = palette_index

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var origin_offset := Vector3.ZERO

	if centered:
		origin_offset = Vector3(dims.x, dims.y, dims.z) * (0.5 * voxel_size)

	for axis in range(3):
		var u_axis: int = (axis + 1) % 3
		var v_axis: int = (axis + 2) % 3
		var axis_length: int = _component(dims, axis)
		var u_length: int = _component(dims, u_axis)
		var v_length: int = _component(dims, v_axis)

		for side in range(2):
			var positive: bool = (side == 1)

			for plane in range(axis_length + 1):
				var mask := PackedInt32Array()
				mask.resize(u_length * v_length)
				mask.fill(-1)

				for mask_v in range(v_length):
					for mask_u in range(u_length):
						var source_axis: int = plane - 1 if positive else plane
						var neighbour_axis: int = plane if positive else plane - 1

						if source_axis < 0 or source_axis >= axis_length:
							continue

						var source_pos := _grid_position(
							axis, source_axis, u_axis, mask_u, v_axis, mask_v
						)
						var source_palette: int = occupancy[_linear_index(source_pos, dims)]
						if source_palette < 0:
							continue

						var neighbour_pos := _grid_position(axis, neighbour_axis, u_axis, mask_u, v_axis, mask_v)
						var neighbour_palette: int = -1

						if _is_inside(neighbour_pos, dims):
							neighbour_palette = occupancy[_linear_index(neighbour_pos, dims)]

						if neighbour_palette < 0:
							mask[mask_u + mask_v * u_length] = source_palette

				var row := 0

				while row < v_length:
					var column := 0

					while column < u_length:
						var face_palette: int = mask[column + row * u_length]

						if face_palette < 0:
							column += 1
							continue

						var rect_width := 1

						while column + rect_width < u_length:
							if mask[column + rect_width + row * u_length] != face_palette:
								break
							rect_width += 1

						var rect_height := 1

						while row + rect_height < v_length:
							var row_matches := true

							for x in range(rect_width):
								if mask[column + x + (row + rect_height) * u_length] != face_palette:
									row_matches = false
									break
							if not row_matches:
								break

							rect_height += 1

						var face_color := Color.WHITE

						if face_palette >= 0 and face_palette < data.palette.size():
							face_color = data.palette[face_palette]

						_append_quad(vertices, normals, colors, uvs, indices, axis, positive, plane, u_axis, v_axis, column, row, rect_width, rect_height, voxel_size, origin_offset, face_color)

						for y in range(rect_height):
							for x in range(rect_width):
								mask[column + x + (row + y) * u_length] = -1

						column += rect_width
					row += 1

	if vertices.size() == 0:
		return result

	var arrays: Array = []

	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color.WHITE
	material.roughness = 1.0

	result.surface_set_material(0, material)
	return result

static func _append_quad(vertices: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, uvs: PackedVector2Array, indices: PackedInt32Array, axis: int, positive: bool, plane: int, u_axis: int, v_axis: int, u: int, v: int, width: int, height: int, voxel_size: float, origin_offset: Vector3, face_color: Color) -> void:
	var a_grid := _grid_position(axis, plane, u_axis, u, v_axis, v)
	var b_grid := _grid_position(axis, plane, u_axis, u + width, v_axis, v)
	var c_grid := _grid_position(axis, plane, u_axis, u + width, v_axis, v + height)
	var d_grid := _grid_position(axis, plane, u_axis, u, v_axis, v + height)
	var a := Vector3(float(a_grid.x), float(a_grid.y), float(a_grid.z)) * voxel_size - origin_offset
	var b := Vector3(float(b_grid.x), float(b_grid.y), float(b_grid.z)) * voxel_size - origin_offset
	var c := Vector3(float(c_grid.x), float(c_grid.y), float(c_grid.z)) * voxel_size - origin_offset
	var d := Vector3(float(d_grid.x), float(d_grid.y), float(d_grid.z)) * voxel_size - origin_offset
	var face_normal := _axis_normal(axis, positive)
	var first_vertex: int = vertices.size()

	vertices.append(a)
	vertices.append(b)
	vertices.append(c)
	vertices.append(d)

	for i in range(4):
		normals.append(face_normal)
		colors.append(face_color)

	uvs.append(Vector2(0.0, 0.0))
	uvs.append(Vector2(float(width), 0.0))
	uvs.append(Vector2(float(width), float(height)))
	uvs.append(Vector2(0.0, float(height)))

	if positive:
		indices.append(first_vertex)
		indices.append(first_vertex + 2)
		indices.append(first_vertex + 1)
		indices.append(first_vertex)
		indices.append(first_vertex + 3)
		indices.append(first_vertex + 2)
	else:
		indices.append(first_vertex)
		indices.append(first_vertex + 1)
		indices.append(first_vertex + 2)
		indices.append(first_vertex)
		indices.append(first_vertex + 2)
		indices.append(first_vertex + 3)

static func _grid_position(axis: int, axis_value: int, u_axis: int, u_value: int, v_axis: int, v_value: int) -> Vector3i:
	var components := [0, 0, 0]

	components[axis] = axis_value
	components[u_axis] = u_value
	components[v_axis] = v_value

	return Vector3i(components[0], components[1], components[2])

static func _axis_normal(axis: int, positive: bool) -> Vector3:
	var sign_value := 1.0 if positive else -1.0

	match axis:
		0:
			return Vector3(sign_value, 0.0, 0.0)
		1:
			return Vector3(0.0, sign_value, 0.0)
		_:
			return Vector3(0.0, 0.0, sign_value)

static func _component(value: Vector3i, axis: int) -> int:
	match axis:
		0:
			return value.x
		1:
			return value.y
		_:
			return value.z

static func _linear_index(p: Vector3i, dims: Vector3i) -> int:
	return (p.x * dims.y + p.y) * dims.z + p.z

static func _is_inside(p: Vector3i, dims: Vector3i) -> bool:
	return (p.x >= 0 and p.x < dims.x and p.y >= 0 and p.y < dims.y and p.z >= 0 and p.z < dims.z)
