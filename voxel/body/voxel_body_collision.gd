class_name VoxelBodyCollision
extends RefCounted
## Collision shapes of one VoxelBody, per chunk.
##
## Jolt rebuilds a body's whole compound shape on every shape add or remove, so the number of
## shape operations per edit matters more than anything else:
## - Frozen (anchored) bodies use one ConcavePolygonShape3D per chunk, updated in place, so an
##   edit adds or removes no shapes at all. It is the chunk's render mesh (in voxel units,
##   scaled by the shape owner's transform): the mesher merges faces by shape alone, so it is
##   as light as the shape allows.
## - Dynamic bodies cannot use concave shapes, so they use boxes; an edit only removes the boxes
##   that changed and adds the new ones. A sheet (see VoxelBody.min_collision_thickness) has its
##   boxes stretched to a slab that thick along its thin axis.

## Rebuilds touching at least this many chunks on a frozen body batch their shape changes.
const BATCH_MIN_CHUNKS := 6

var _body: VoxelBody
## Dynamic bodies: per chunk, packed box key -> shape owner id.
var _boxes: Array[Dictionary] = []
## Frozen bodies: per chunk, the trimesh shape (null until the chunk has one) and its owner.
var _trimesh: Array[ConcavePolygonShape3D] = []
var _trimesh_owner := PackedInt32Array()


func _init(body: VoxelBody) -> void:
	_body = body


func resize(chunk_count: int) -> void:
	_boxes.resize(chunk_count)
	for ci in chunk_count:
		_boxes[ci] = {}
	_trimesh.resize(chunk_count)
	_trimesh_owner.resize(chunk_count)


## Rebuilds chunk ci's collision. mesh_arrays: the chunk's current mesh ([] if empty), which
## frozen bodies use as their trimesh. boxes: the chunk's boxes if known (from a template),
## else they are worked out. Returns the boxes used (dynamic bodies), for templates to keep.
func rebuild_chunk(ci: int, mesh_arrays: Array, boxes: Array[Vector3i] = []) -> Array[Vector3i]:
	if _body.freeze:
		rebuild_trimesh(ci, mesh_arrays)
		return []
	return rebuild_boxes(ci, boxes)


## The grid collision is built from, and the scale of its cells (voxel_size, or the block size).
func _source_grid() -> VoxelGrid:
	_body.sync_coarse()
	return _body.coarse if _body.coarse != null else _body.grid


func _cell_size() -> float:
	return _body.voxel_size * _body.collision_cell


## Chunk ci's region in the collision grid: (origin, extent).
func _region(ci: int) -> Array[Vector3i]:
	var f := _body.collision_cell
	var origin := _body.chunks.origin(ci) / f
	var extent := ((_body.chunks.origin(ci) + _body.chunks.extent(ci) + Vector3i.ONE * (f - 1)) / f) - origin
	return [origin, extent]


func rebuild_trimesh(ci: int, mesh_arrays: Array) -> void:
	var shape := _trimesh[ci]
	if _body.coarse != null and _body.get_chunk_count(ci) > 0:
		# Built from the blocks instead of the drawn mesh.
		var region := _region(ci)
		mesh_arrays = VoxelChunkMesher.build(_source_grid(), region[0], region[1])
	elif _body.coarse != null:
		mesh_arrays = []
	if mesh_arrays.is_empty():
		if shape != null:
			_body.remove_shape_owner(_trimesh_owner[ci])
			_trimesh[ci] = null
		return
	# The mesh is a triangle soup in voxel units: exactly what the shape takes, scaled below.
	var faces: PackedVector3Array = mesh_arrays[Mesh.ARRAY_VERTEX]
	if shape != null:
		# In place: no shape add or remove, so no compound rebuild.
		shape.set_faces(faces)
		return
	shape = ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var owner_id := _body.create_shape_owner(_body)
	_body.shape_owner_set_transform(owner_id, Transform3D(Basis.from_scale(Vector3.ONE * _cell_size()), Vector3.ZERO))
	_body.shape_owner_add_shape(owner_id, shape)
	_trimesh[ci] = shape
	_trimesh_owner[ci] = owner_id


## Rebuilds chunk ci's boxes (worked out unless given). Returns them.
func rebuild_boxes(ci: int, boxes: Array[Vector3i] = []) -> Array[Vector3i]:
	var old: Dictionary = _boxes[ci]
	var fresh := {}
	if _body.get_chunk_count(ci) > 0:
		var voxel_size := _cell_size()
		if boxes.is_empty():
			var region := _region(ci)
			boxes = VoxelBoxBuilder.build(_source_grid(), region[0], region[1])
		var extent := _body.get_extent()
		var thin_axis := _sheet_axis(extent)
		for i in range(0, boxes.size(), 2):
			var key := _box_key(boxes[i], boxes[i + 1])
			if old.has(key):
				fresh[key] = old[key]
				old.erase(key)
				continue
			var box_size := Vector3(boxes[i + 1]) * voxel_size
			var centre := Vector3(boxes[i]) * voxel_size + box_size * 0.5
			if thin_axis >= 0:
				box_size[thin_axis] = VoxelBody.min_collision_thickness
				centre[thin_axis] = extent[thin_axis] * 0.5
			var shape := BoxShape3D.new()
			shape.size = box_size
			var owner_id := _body.create_shape_owner(_body)
			_body.shape_owner_set_transform(owner_id, Transform3D(Basis.IDENTITY, centre))
			_body.shape_owner_add_shape(owner_id, shape)
			fresh[key] = owner_id
	for key: int in old:
		_body.remove_shape_owner(old[key])
	_boxes[ci] = fresh
	return boxes


## Jolt rebuilds the compound shape after every change while the body is in the physics space,
## but defers it while the body is outside. For many changes on a frozen body, step outside the
## space and back (end_batch). Only frozen bodies, or any body on its first build (force): they
## have no velocity to lose, and this runs before the physics step, so contacts are unaffected.
## Returns the space to restore, or an invalid RID when batching does not apply.
func begin_batch(chunk_count: int, force := false) -> RID:
	if not _body.is_inside_tree():
		return RID()
	if not force and (not _body.freeze or chunk_count < BATCH_MIN_CHUNKS):
		return RID()
	var space := PhysicsServer3D.body_get_space(_body.get_rid())
	PhysicsServer3D.body_set_space(_body.get_rid(), RID())
	return space


func end_batch(space: RID) -> void:
	if space.is_valid():
		PhysicsServer3D.body_set_space(_body.get_rid(), space)


## Packs a box into one int: 12 bits per min component, 5 bits per (size - 1).
## The axis along which a body of this extent is a sheet (thin along it, wide across the other
## two), or -1.
static func _sheet_axis(extent: Vector3) -> int:
	var thin := -1
	for axis in 3:
		if extent[axis] < VoxelBody.min_collision_thickness:
			if thin >= 0:
				return -1
			thin = axis
		elif extent[axis] < VoxelBody.min_sheet_width:
			return -1
	return thin


static func _box_key(box_min: Vector3i, box_size: Vector3i) -> int:
	return box_min.x | (box_min.y << 12) | (box_min.z << 24) \
			| ((box_size.x - 1) << 36) | ((box_size.y - 1) << 41) | ((box_size.z - 1) << 46)
