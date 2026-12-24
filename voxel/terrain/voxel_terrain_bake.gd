@tool
class_name VoxelTerrainBake
extends Resource
## The meshes of a VoxelTerrain, kept on disk. Made by the editor (or a run from it) when they
## are missing or the map changed; an exported game takes them as they are.

## Raise when build() makes something else of the same map.
const VERSION := 1
const FOLDER := "res://baked/"
## Columns per mesh, along each side: small enough to leave out what is behind the camera.
const CHUNK := 128
## Faces overlap by this share of a column, which closes the hairline gaps between big faces and
## small ones (see VoxelChunkMesher.QUAD_OVERLAP).
const OVERLAP := 0.002

@export var key := 0
@export var meshes: Array[ArrayMesh] = []


static func get_meshes(terrain: VoxelTerrain) -> Array[ArrayMesh]:
	var path := FOLDER + terrain.map.resource_path.trim_prefix("res://").get_basename() + ".terrain.res"
	var bake: VoxelTerrainBake = null
	if ResourceLoader.exists(path):
		bake = load(path) as VoxelTerrainBake
	if bake != null and not OS.has_feature("editor"):
		return bake.meshes
	var image := terrain.map.get_image()
	var wanted := hash([VERSION, terrain.cell_size, terrain.height_step, terrain.zero_level, hash(image.get_data())])
	if bake != null and bake.key == wanted:
		return bake.meshes
	bake = VoxelTerrainBake.new()
	bake.key = wanted
	bake.meshes = build(image, terrain.cell_size, terrain.height_step, terrain.zero_level)
	if OS.has_feature("editor"):
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		ResourceSaver.save(bake, path, ResourceSaver.FLAG_COMPRESS)
		bake.take_over_path(path)
	else:
		push_warning("Terrain '%s' isn't baked." % path)
	return bake.meshes


## Meshes for a map, a chunk each. The middle of the map is the origin.
static func build(image: Image, cell: float, step: float, zero: int) -> Array[ArrayMesh]:
	image = image.duplicate() as Image
	image.convert(Image.FORMAT_RGB8)
	var size := image.get_size()
	var data := image.get_data()
	var heights := PackedInt32Array()
	heights.resize(size.x * size.y)
	for i in heights.size():
		heights[i] = data[i * 3 + 2] - zero
	var out: Array[ArrayMesh] = []
	for z in range(0, size.y, CHUNK):
		for x in range(0, size.x, CHUNK):
			var chunk := Chunk.new(heights, size, cell, step)
			var mesh := chunk.build(Rect2i(x, z, mini(CHUNK, size.x - x), mini(CHUNK, size.y - z)))
			if mesh != null:
				out.append(mesh)
	return out


class Chunk:
	var _heights: PackedInt32Array
	var _size: Vector2i
	var _cell: float
	var _step: float
	var _origin: Vector3
	var _vertices := PackedVector3Array()
	var _normals := PackedVector3Array()

	func _init(heights: PackedInt32Array, size: Vector2i, cell: float, step: float) -> void:
		_heights = heights
		_size = size
		_cell = cell
		_step = step
		_origin = Vector3(-size.x * 0.5 * cell, 0.0, -size.y * 0.5 * cell)

	func build(area: Rect2i) -> ArrayMesh:
		_tops(area)
		_sides(area, true)
		_sides(area, false)
		if _vertices.is_empty():
			return null
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _vertices
		arrays[Mesh.ARRAY_NORMAL] = _normals
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh

	## Columns of one height side by side share a face: as wide as it goes, then as deep.
	func _tops(area: Rect2i) -> void:
		var done := PackedByteArray()
		done.resize(area.size.x * area.size.y)
		for z in area.size.y:
			var row := (area.position.y + z) * _size.x + area.position.x
			var x := 0
			while x < area.size.x:
				if done[z * area.size.x + x] != 0:
					x += 1
					continue
				var h := _heights[row + x]
				var w := 1
				while x + w < area.size.x and _heights[row + x + w] == h and done[z * area.size.x + x + w] == 0:
					w += 1
				var d := 1
				while z + d < area.size.y and _row_matches(row + x + d * _size.x, w, h, done, (z + d) * area.size.x + x):
					d += 1
				for dz in d:
					var at := (z + dz) * area.size.x + x
					for dx in w:
						done[at + dx] = 1
				var lo := Vector2(area.position.x + x - OVERLAP, area.position.y + z - OVERLAP)
				var hi := Vector2(area.position.x + x + w + OVERLAP, area.position.y + z + d + OVERLAP)
				_quad(_at(lo.x, h, lo.y), _at(hi.x, h, lo.y), _at(hi.x, h, hi.y), _at(lo.x, h, hi.y), Vector3.UP)
				x += w

	func _row_matches(from: int, count: int, h: int, done: PackedByteArray, done_from: int) -> bool:
		for i in count:
			if _heights[from + i] != h or done[done_from + i] != 0:
				return false
		return true

	## Walls where a column stands above its neighbour (towards +X/-X, or +Z/-Z), merged along
	## their length where top and bottom stay the same. Nothing at the map's edge.
	func _sides(area: Rect2i, along_x: bool) -> void:
		var reach := 1 if along_x else _size.x
		var outer := area.size.x if along_x else area.size.y
		var inner := area.size.y if along_x else area.size.x
		for o in outer:
			var column := (area.position.x if along_x else area.position.y) + o
			if column == 0:
				continue
			var top := 0
			var bottom := 0
			var start := -1
			for i in inner + 1:
				var a := 0
				var b := 0
				if i < inner:
					var here := (area.position.y + i) * _size.x + column if along_x else column * _size.x + area.position.x + i
					a = _heights[here]
					b = _heights[here - reach]
				if start >= 0 and (a != top or b != bottom):
					_wall(along_x, column, (area.position.y if along_x else area.position.x) + start,
							(area.position.y if along_x else area.position.x) + i, top, bottom)
					start = -1
				if start < 0 and a != b:
					start = i
					top = a
					bottom = b

	## here: height of the columns from `at` on; before: of those just before it.
	func _wall(along_x: bool, at: int, from: int, to: int, here: int, before: int) -> void:
		var low := mini(here, before)
		var high := maxi(here, before)
		var sign_out := -1.0 if here > before else 1.0
		var a := from - OVERLAP
		var b := to + OVERLAP
		if along_x:
			var normal := Vector3(sign_out, 0, 0)
			if sign_out < 0.0:
				_quad(_at(at, low, a), _at(at, high, a), _at(at, high, b), _at(at, low, b), normal)
			else:
				_quad(_at(at, low, b), _at(at, high, b), _at(at, high, a), _at(at, low, a), normal)
		else:
			var normal := Vector3(0, 0, sign_out)
			if sign_out < 0.0:
				_quad(_at(b, low, at), _at(b, high, at), _at(a, high, at), _at(a, low, at), normal)
			else:
				_quad(_at(a, low, at), _at(a, high, at), _at(b, high, at), _at(b, low, at), normal)

	func _at(x: float, h: float, z: float) -> Vector3:
		return _origin + Vector3(x * _cell, h * _step, z * _cell)

	## Corners clockwise seen from outside (Godot's front).
	func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> void:
		for v: Vector3 in [a, b, c, a, c, d]:
			_vertices.append(v)
			_normals.append(normal)
