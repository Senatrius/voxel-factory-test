class_name VoxelBody
extends RigidBody3D
## A rigid body made of voxels that can be carved at runtime.
##
## The grid is split into CHUNK_SIZE^3 chunks. Each chunk owns one mesh and its own collision,
## and only chunks touched by an edit are rebuilt. After every edit the splitter checks whether
## part of the body was cut loose; loose parts become new VoxelBodies.
## The body origin is the grid's minimum corner.
##
## Collision: Jolt rebuilds a body's whole compound shape on every shape add or remove, so the
## number of shape operations per edit matters more than anything else.
## - Anchored (frozen) bodies use one ConcavePolygonShape3D per chunk, updated in place.
## - Dynamic bodies cannot use concave shapes, so they use boxes; an edit only removes boxes
##   that changed and adds the new ones.

signal carved(removed_count: int)

const CHUNK_SIZE := 16
## Loose pieces smaller than this are deleted (they become "slag") instead of simulated.
const MIN_PIECE_VOXELS := 8
const _SHADER := preload("res://voxel/voxel.gdshader")

## Edge length of one voxel in meters.
@export var voxel_size := 0.03
## Kilograms per cubic meter of voxel volume.
@export var density := 7850.0
## Anchored bodies are frozen in place. Pieces cut from them are always dynamic.
@export var anchored := false:
	set(value):
		anchored = value
		freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		freeze = value

var grid: VoxelGrid
var palette: PackedColorArray
var solid_count := 0

var _sum := Vector3i.ZERO
var _chunk_dims := Vector3i.ZERO
var _chunk_counts := PackedInt32Array()
var _chunk_meshes: Array[MeshInstance3D] = []
## Dynamic bodies: per chunk, packed box key -> shape owner id.
var _chunk_boxes: Array[Dictionary] = []
## Anchored bodies: per chunk, the trimesh shape (null when the chunk has no owner yet).
var _chunk_trimesh: Array[ConcavePolygonShape3D] = []
var _chunk_trimesh_owner := PackedInt32Array()
var _dirty: Dictionary[int, bool] = {}
var _visual: Node3D
var _splitter := VoxelSplitter.new()

static var _material: ShaderMaterial


## Call before adding the body to the tree.
func setup(p_grid: VoxelGrid, p_palette: PackedColorArray) -> void:
	grid = p_grid
	palette = p_palette


func _ready() -> void:
	add_to_group(&"voxel_bodies")
	if grid == null:
		push_error("VoxelBody '%s' has no grid; call setup() before adding it to the tree." % name)
		return
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = _SHADER

	_visual = Node3D.new()
	_visual.name = "Visual"
	_visual.scale = Vector3.ONE * voxel_size
	add_child(_visual)

	_chunk_dims = (grid.size + Vector3i.ONE * (CHUNK_SIZE - 1)) / CHUNK_SIZE
	var chunk_total := _chunk_dims.x * _chunk_dims.y * _chunk_dims.z
	_chunk_counts.resize(chunk_total)
	_chunk_meshes.resize(chunk_total)
	_chunk_boxes.resize(chunk_total)
	for ci in chunk_total:
		_chunk_boxes[ci] = {}
	_chunk_trimesh.resize(chunk_total)
	_chunk_trimesh_owner.resize(chunk_total)

	solid_count = 0
	_sum = Vector3i.ZERO
	var cells := grid.cells
	for i in cells.size():
		if cells[i] != 0:
			var p := grid.position_of(i)
			_chunk_counts[_chunk_index_of(p)] += 1
			_sum += p
			solid_count += 1

	for ci in chunk_total:
		if _chunk_counts[ci] > 0:
			_dirty[ci] = true
	_rebuild_dirty_chunks()
	_update_mass()
	VoxelStats.record_edit(0, 0, 0, 0, 0, 0)


func get_mass_kg() -> float:
	return mass


## Size of the occupied region in meters (uses the grid bounds, which is fine for pieces).
func get_extent() -> Vector3:
	return Vector3(grid.size) * voxel_size


## Removes every voxel whose center lies inside the sphere. Returns how many were removed.
func carve_sphere(world_center: Vector3, radius: float) -> int:
	if grid == null:
		return 0
	var t0 := Time.get_ticks_usec()
	var center := to_local(world_center) / voxel_size
	var r := radius / voxel_size
	var lo := Vector3i((center - Vector3.ONE * r).floor()).max(Vector3i.ZERO)
	var hi := Vector3i((center + Vector3.ONE * r).ceil()).min(grid.size - Vector3i.ONE)
	var r2 := r * r
	var cells := grid.cells
	var removed := PackedInt32Array()

	for z in range(lo.z, hi.z + 1):
		var dz := float(z) + 0.5 - center.z
		for y in range(lo.y, hi.y + 1):
			var dy := float(y) + 0.5 - center.y
			var row := y * grid.stride_y + z * grid.stride_z
			for x in range(lo.x, hi.x + 1):
				var dx := float(x) + 0.5 - center.x
				if dx * dx + dy * dy + dz * dz > r2:
					continue
				var idx := row + x
				if cells[idx] != 0:
					cells[idx] = 0
					removed.append(idx)

	if removed.is_empty():
		return 0
	grid.cells = cells
	_apply_removed(removed)
	var t1 := Time.get_ticks_usec()

	var seeds := _solid_neighbours(removed)
	var pieces := _splitter.find_detached(grid, seeds)
	for piece in pieces:
		_detach(piece)
	var t2 := Time.get_ticks_usec()

	var timings := _rebuild_dirty_chunks()
	if solid_count == 0:
		queue_free()
	else:
		_update_mass()

	VoxelStats.record_edit(t1 - t0, t2 - t1, timings.x, timings.y, timings.z, removed.size())
	carved.emit(removed.size())
	return removed.size()


func _apply_removed(removed: PackedInt32Array) -> void:
	for idx in removed:
		var p := grid.position_of(idx)
		_chunk_counts[_chunk_index_of(p)] -= 1
		_sum -= p
		solid_count -= 1
		_mark_dirty_around(p)


## Marks the chunk holding p and any neighbouring chunk whose faces it could expose.
func _mark_dirty_around(p: Vector3i) -> void:
	var c := p / CHUNK_SIZE
	var l := p - c * CHUNK_SIZE
	_dirty[_chunk_index(c)] = true
	if l.x == 0 and c.x > 0:
		_dirty[_chunk_index(c - Vector3i(1, 0, 0))] = true
	if l.x == CHUNK_SIZE - 1 and c.x + 1 < _chunk_dims.x:
		_dirty[_chunk_index(c + Vector3i(1, 0, 0))] = true
	if l.y == 0 and c.y > 0:
		_dirty[_chunk_index(c - Vector3i(0, 1, 0))] = true
	if l.y == CHUNK_SIZE - 1 and c.y + 1 < _chunk_dims.y:
		_dirty[_chunk_index(c + Vector3i(0, 1, 0))] = true
	if l.z == 0 and c.z > 0:
		_dirty[_chunk_index(c - Vector3i(0, 0, 1))] = true
	if l.z == CHUNK_SIZE - 1 and c.z + 1 < _chunk_dims.z:
		_dirty[_chunk_index(c + Vector3i(0, 0, 1))] = true


func _solid_neighbours(removed: PackedInt32Array) -> PackedInt32Array:
	var seeds := PackedInt32Array()
	var cells := grid.cells
	var offsets: Array[Vector3i] = [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0),
		Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1),
	]
	for idx in removed:
		var p := grid.position_of(idx)
		for o in offsets:
			var q := p + o
			if grid.is_inside(q):
				var qi := grid.index_of(q)
				if cells[qi] != 0:
					seeds.append(qi)
	return seeds


## Moves the given cells out of this body into a new dynamic VoxelBody.
func _detach(piece: PackedInt32Array) -> void:
	var lo := Vector3i(1 << 30, 1 << 30, 1 << 30)
	var hi := -lo
	for idx in piece:
		var p := grid.position_of(idx)
		lo = lo.min(p)
		hi = hi.max(p)

	var keep_as_body := piece.size() >= MIN_PIECE_VOXELS
	var piece_grid: VoxelGrid = VoxelGrid.new(hi - lo + Vector3i.ONE) if keep_as_body else null
	var cells := grid.cells
	for idx in piece:
		var p := grid.position_of(idx)
		if keep_as_body:
			piece_grid.set_cell(p - lo, cells[idx])
		cells[idx] = 0
	grid.cells = cells
	_apply_removed(piece)
	VoxelStats.pieces_detached += 1

	if not keep_as_body or get_parent() == null:
		return

	var body := VoxelBody.new()
	body.name = "%sPiece" % name
	body.voxel_size = voxel_size
	body.density = density
	body.collision_layer = collision_layer
	body.collision_mask = collision_mask
	body.setup(piece_grid, palette)
	var offset := Transform3D(Basis.IDENTITY, Vector3(lo) * voxel_size)
	get_parent().add_child(body)
	body.global_transform = global_transform * offset
	if not freeze:
		var lever := body.global_transform * body.center_of_mass - global_transform * center_of_mass
		body.linear_velocity = linear_velocity + angular_velocity.cross(lever)
		body.angular_velocity = angular_velocity


## Rebuilds meshes and colliders of dirty chunks. Returns (mesh usec, collision usec, chunk count).
func _rebuild_dirty_chunks() -> Vector3i:
	var mesh_time := 0
	var collision_time := 0
	var count := _dirty.size()
	for ci: int in _dirty:
		var t0 := Time.get_ticks_usec()
		var arrays := _rebuild_chunk_mesh(ci)
		var t1 := Time.get_ticks_usec()
		if freeze:
			_rebuild_chunk_trimesh(ci, arrays)
		else:
			_rebuild_chunk_boxes(ci)
		collision_time += Time.get_ticks_usec() - t1
		mesh_time += t1 - t0
	_dirty.clear()
	return Vector3i(mesh_time, collision_time, count)


func _rebuild_chunk_mesh(ci: int) -> Array:
	var arrays: Array = []
	if _chunk_counts[ci] > 0:
		var origin := _chunk_origin(ci)
		arrays = VoxelChunkMesher.build(grid, origin, _chunk_extent(origin), palette)

	var instance := _chunk_meshes[ci]
	if arrays.is_empty():
		if instance != null:
			instance.queue_free()
			_chunk_meshes[ci] = null
		return arrays

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _material)
	if instance == null:
		instance = MeshInstance3D.new()
		instance.name = "Chunk%d" % ci
		_visual.add_child(instance)
		_chunk_meshes[ci] = instance
	instance.mesh = mesh
	return arrays


func _rebuild_chunk_trimesh(ci: int, arrays: Array) -> void:
	var shape := _chunk_trimesh[ci]
	if arrays.is_empty():
		if shape != null:
			remove_shape_owner(_chunk_trimesh_owner[ci])
			_chunk_trimesh[ci] = null
		return
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var faces := PackedVector3Array()
	faces.resize(indices.size())
	for i in indices.size():
		faces[i] = vertices[indices[i]] * voxel_size
	if shape == null:
		shape = ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		var owner_id := create_shape_owner(self)
		shape_owner_add_shape(owner_id, shape)
		_chunk_trimesh[ci] = shape
		_chunk_trimesh_owner[ci] = owner_id
	else:
		# In-place update: no shape add/remove, so no compound rebuild per shape.
		shape.set_faces(faces)


func _rebuild_chunk_boxes(ci: int) -> void:
	var old: Dictionary = _chunk_boxes[ci]
	var fresh := {}
	if _chunk_counts[ci] > 0:
		var origin := _chunk_origin(ci)
		var boxes := VoxelBoxBuilder.build(grid, origin, _chunk_extent(origin))
		for i in range(0, boxes.size(), 2):
			var key := _box_key(boxes[i], boxes[i + 1])
			if old.has(key):
				fresh[key] = old[key]
				old.erase(key)
				continue
			var box_size := Vector3(boxes[i + 1]) * voxel_size
			var shape := BoxShape3D.new()
			shape.size = box_size
			var owner_id := create_shape_owner(self)
			shape_owner_set_transform(owner_id, Transform3D(Basis.IDENTITY, Vector3(boxes[i]) * voxel_size + box_size * 0.5))
			shape_owner_add_shape(owner_id, shape)
			fresh[key] = owner_id
	for key: int in old:
		remove_shape_owner(old[key])
	_chunk_boxes[ci] = fresh


## Packs a box into one int: 12 bits per min component, 5 bits per (size - 1).
static func _box_key(box_min: Vector3i, box_size: Vector3i) -> int:
	return box_min.x | (box_min.y << 12) | (box_min.z << 24) \
			| ((box_size.x - 1) << 36) | ((box_size.y - 1) << 41) | ((box_size.z - 1) << 46)


func _update_mass() -> void:
	var voxel_volume := voxel_size * voxel_size * voxel_size
	mass = maxf(solid_count * voxel_volume * density, 0.05)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = (Vector3(_sum) / float(solid_count) + Vector3.ONE * 0.5) * voxel_size


func _chunk_index_of(p: Vector3i) -> int:
	return _chunk_index(p / CHUNK_SIZE)


func _chunk_index(c: Vector3i) -> int:
	return c.x + c.y * _chunk_dims.x + c.z * _chunk_dims.x * _chunk_dims.y


@warning_ignore("integer_division")
func _chunk_origin(ci: int) -> Vector3i:
	var plane := _chunk_dims.x * _chunk_dims.y
	var z := ci / plane
	var rem := ci - z * plane
	var y := rem / _chunk_dims.x
	return Vector3i(rem - y * _chunk_dims.x, y, z) * CHUNK_SIZE


func _chunk_extent(origin: Vector3i) -> Vector3i:
	return (grid.size - origin).min(Vector3i.ONE * CHUNK_SIZE)
