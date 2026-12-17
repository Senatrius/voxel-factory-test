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
## - Simple collision (VoxelBody.collision_detail): a moving body collides as ONE shape, a box
##   when its voxels fill most of their bounds, else the convex hull of its boxes' corners. In a
##   pile, every touching pair of compounds tests box against box, so contacts grow with the
##   square of the box count: one shape per body keeps a pile cheap. The boxes are still worked
##   out (templates keep them), only not added as shapes; asking for detail adds them from the
##   list and takes the simple shape away. A sheet's simple shape is a slab too.

## Rebuilds touching at least this many chunks on a frozen body batch their shape changes.
const BATCH_MIN_CHUNKS := 6
## The simple shape is a box when the voxels fill at least this share of their bounds, or reach
## all eight corners of them (a crate, a locker: hollow, but their hull is the box anyway).
const FILL_FOR_BOX := 0.8
## A hull from more corner points than this is reduced to the outline of horizontal slabs.
const MAX_HULL_POINTS := 512
const HULL_SLABS := 12
## Rounding of the simple shape's edges (m; the physics engine's convex radius), at most this
## share of the body's smallest side.
const SIMPLE_MARGIN := 0.01
## The simple shape replaces the exact boxes only where it overlaps nothing by more than this (m).
const FIT_TOLERANCE := 0.01
## Seconds between rebuilds of the simple shape while voxels keep going (burning, melting): every
## shape change resets the body's contacts and mass, and a body resting through dozens of them a
## second creeps across the floor. Removing voxels only shrinks the shape, so in between the
## simple shape is a little too big for a moment, never too small.
const SIMPLE_REBUILD_INTERVAL := 0.5

var _body: VoxelBody
## Dynamic bodies: per chunk, packed box key -> shape owner id (-1: not added, simple collision).
var _boxes: Array[Dictionary] = []
var _detailed := true
var _simple_owner := -1
var _simple_dirty := false
## When the simple shape was last built (Time.get_ticks_msec()).
var _simple_built_at := -100000
## Frozen bodies: per chunk, the trimesh shape (null until the chunk has one) and its owner.
var _trimesh: Array[ConcavePolygonShape3D] = []
var _trimesh_owner := PackedInt32Array()


func _init(body: VoxelBody) -> void:
	_body = body


## Whether the body collides with its exact boxes now (not its simple shape).
func is_detailed() -> bool:
	return _detailed


## Sets the mode before the first build (no shapes yet).
func start_detailed(on: bool) -> void:
	_detailed = on


## Switches between the exact boxes and the simple shape.
func set_detailed(on: bool) -> void:
	if on == _detailed:
		return
	_detailed = on
	for ci in _boxes.size():
		var chunk: Dictionary = _boxes[ci]
		for key: int in chunk.keys():
			if on and chunk[key] < 0:
				chunk[key] = _add_box(key)
			elif not on and chunk[key] >= 0:
				_body.remove_shape_owner(chunk[key])
				chunk[key] = -1
	if on:
		_remove_simple()
	else:
		_simple_dirty = true
		flush()


## Brings the simple shape up to date after box rebuilds (end_batch calls it), at most every
## SIMPLE_REBUILD_INTERVAL (the body's _physics_process calls it again until it is).
func flush() -> void:
	if not _simple_dirty or _detailed:
		return
	var now := Time.get_ticks_msec()
	if _simple_owner >= 0 and now - _simple_built_at < SIMPLE_REBUILD_INTERVAL * 1000.0:
		return
	_simple_dirty = false
	_simple_built_at = now
	_build_simple()


## Whether a simple shape rebuild is waiting.
func is_flush_pending() -> bool:
	return _simple_dirty and not _detailed


func get_simple_shape() -> Shape3D:
	if _simple_owner < 0:
		return null
	return _body.shape_owner_get_shape(_simple_owner, 0)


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
		if boxes.is_empty():
			var region := _region(ci)
			boxes = VoxelBoxBuilder.build(_source_grid(), region[0], region[1])
		for i in range(0, boxes.size(), 2):
			var key := _box_key(boxes[i], boxes[i + 1])
			if old.has(key):
				fresh[key] = old[key]
				old.erase(key)
				continue
			fresh[key] = _add_box(key) if _detailed else -1
			_simple_dirty = true
	for key: int in old:
		_simple_dirty = true
		if old[key] >= 0:
			_body.remove_shape_owner(old[key])
	_boxes[ci] = fresh
	return boxes


## Adds the box `key` stands for as a shape. Returns its owner id.
func _add_box(key: int) -> int:
	var voxel_size := _cell_size()
	var extent := _body.get_extent()
	var thin_axis := _sheet_axis(extent)
	var box_size := Vector3(_key_size(key)) * voxel_size
	var centre := Vector3(_key_min(key)) * voxel_size + box_size * 0.5
	if thin_axis >= 0:
		box_size[thin_axis] = VoxelBody.min_collision_thickness
		centre[thin_axis] = extent[thin_axis] * 0.5
	var shape := BoxShape3D.new()
	shape.size = box_size
	var owner_id := _body.create_shape_owner(_body)
	_body.shape_owner_set_transform(owner_id, Transform3D(Basis.IDENTITY, centre))
	_body.shape_owner_add_shape(owner_id, shape)
	return owner_id


## Whether the simple shape would fit where the body is now: overlapping nothing it collides with
## by more than FIT_TOLERANCE. Going simple where it doesn't fit (a shelf in its notches between
## posts) would push the body out, or wedge it.
func simple_fits() -> bool:
	var simple := _compute_simple()
	if simple.is_empty() or not _body.is_inside_tree():
		return true
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = simple[0]
	params.transform = _body.global_transform * Transform3D(Basis.IDENTITY, simple[1])
	params.collision_mask = _body.collision_mask
	var exclude: Array[RID] = [_body.get_rid()]
	for other in _body.get_collision_exceptions():
		if is_instance_valid(other) and other.is_inside_tree():
			exclude.append(other.get_rid())
	params.exclude = exclude
	var points := _body.get_world_3d().direct_space_state.collide_shape(params, 32)
	for i in range(0, points.size() - 1, 2):
		if points[i].distance_to(points[i + 1]) > FIT_TOLERANCE:
			return false
	return true


## The simple shape from all boxes: [shape, origin], or [] if there are none. A box if they fill
## most of their bounds or reach all its corners, else their corners' convex hull.
func _compute_simple() -> Array:
	var cell := _cell_size()
	var extent := _body.get_extent()
	var thin_axis := _sheet_axis(extent)
	var corners: Dictionary[Vector3i, bool] = {}
	var filled := 0
	var lo := Vector3i.MAX
	var hi := Vector3i.MIN
	for chunk: Dictionary in _boxes:
		for key: int in chunk:
			var bmin := _key_min(key)
			var bsize := _key_size(key)
			filled += bsize.x * bsize.y * bsize.z
			lo = lo.min(bmin)
			hi = hi.max(bmin + bsize)
			for c in 8:
				corners[bmin + Vector3i(bsize.x * (c & 1), bsize.y * ((c >> 1) & 1), bsize.z * ((c >> 2) & 1))] = true
	if corners.is_empty():
		return []
	var span := hi - lo
	var shape: Shape3D
	var origin := Vector3.ZERO
	var boxy := filled >= FILL_FOR_BOX * span.x * span.y * span.z
	if not boxy:
		boxy = true
		for c in 8:
			if not corners.has(Vector3i(lo.x if c & 1 == 0 else hi.x, lo.y if c & 2 == 0 else hi.y, lo.z if c & 4 == 0 else hi.z)):
				boxy = false
				break
	if boxy:
		var box := BoxShape3D.new()
		var size := Vector3(span) * cell
		origin = (Vector3(lo) * cell) + size * 0.5
		if thin_axis >= 0:
			size[thin_axis] = VoxelBody.min_collision_thickness
			origin[thin_axis] = extent[thin_axis] * 0.5
		box.size = size
		shape = box
	else:
		var points := PackedVector3Array()
		for corner: Vector3i in corners:
			var p := Vector3(corner) * cell
			if thin_axis >= 0:
				p[thin_axis] = extent[thin_axis] * 0.5 + (VoxelBody.min_collision_thickness * 0.5 if corner[thin_axis] > lo[thin_axis] else -VoxelBody.min_collision_thickness * 0.5)
			points.append(p)
		if points.size() > MAX_HULL_POINTS:
			points = _slab_outline(points, Vector3(lo) * cell, Vector3(hi) * cell)
		var hull := ConvexPolygonShape3D.new()
		hull.points = points
		shape = hull
	shape.margin = minf(SIMPLE_MARGIN, minf(extent.x, minf(extent.y, extent.z)) * 0.1)
	return [shape, origin]


## Brings the simple shape in line with the boxes: in place when it is the same kind, and not at
## all when nothing changed (re-adding a shape resets the body's contacts: a body burning on
## the floor would creep).
func _build_simple() -> void:
	var simple := _compute_simple()
	if simple.is_empty():
		_remove_simple()
		return
	var fresh: Shape3D = simple[0]
	var origin: Vector3 = simple[1]
	var current := get_simple_shape()
	if current != null and current.get_class() == fresh.get_class():
		var box := current as BoxShape3D
		var hull := current as ConvexPolygonShape3D
		if box != null and not box.size.is_equal_approx((fresh as BoxShape3D).size):
			box.size = (fresh as BoxShape3D).size
		elif hull != null and hull.points != (fresh as ConvexPolygonShape3D).points:
			hull.points = (fresh as ConvexPolygonShape3D).points
		if not _body.shape_owner_get_transform(_simple_owner).origin.is_equal_approx(origin):
			_body.shape_owner_set_transform(_simple_owner, Transform3D(Basis.IDENTITY, origin))
		return
	if _simple_owner < 0:
		_simple_owner = _body.create_shape_owner(_body)
	else:
		_body.shape_owner_clear_shapes(_simple_owner)
	_body.shape_owner_set_transform(_simple_owner, Transform3D(Basis.IDENTITY, origin))
	_body.shape_owner_add_shape(_simple_owner, fresh)


func _remove_simple() -> void:
	if _simple_owner >= 0:
		_body.remove_shape_owner(_simple_owner)
		_simple_owner = -1
	_simple_dirty = false


## Fewer hull points: the outline (2D hull in x, z) of each of HULL_SLABS horizontal slabs, at
## the slab's top and bottom. Never smaller than the voxels.
static func _slab_outline(points: PackedVector3Array, lo: Vector3, hi: Vector3) -> PackedVector3Array:
	var slabs: Array[PackedVector2Array] = []
	slabs.resize(HULL_SLABS)
	var height := maxf(hi.y - lo.y, 0.0001)
	for p in points:
		var i := clampi(int((p.y - lo.y) / height * HULL_SLABS), 0, HULL_SLABS - 1)
		slabs[i].append(Vector2(p.x, p.z))
	var out := PackedVector3Array()
	for i in HULL_SLABS:
		if slabs[i].is_empty():
			continue
		var bottom := lo.y + height * i / HULL_SLABS
		var top := lo.y + height * (i + 1) / HULL_SLABS
		for q in Geometry2D.convex_hull(slabs[i]):
			out.append(Vector3(q.x, bottom, q.y))
			out.append(Vector3(q.x, top, q.y))
	return out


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
	flush()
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


static func _key_min(key: int) -> Vector3i:
	return Vector3i(key & 0xFFF, (key >> 12) & 0xFFF, (key >> 24) & 0xFFF)


static func _key_size(key: int) -> Vector3i:
	return Vector3i(((key >> 36) & 31) + 1, ((key >> 41) & 31) + 1, ((key >> 46) & 31) + 1)
