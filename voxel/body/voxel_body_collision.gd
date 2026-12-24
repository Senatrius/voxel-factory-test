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
## - Paving (VoxelBody.collision_pave): grating and perforated sheet collide with their small
##   holes filled (see VoxelPaver), so a shelf is a few flat faces or boxes, not hundreds. The
##   paved grid is kept beside the voxels: an edit re-paves only the cells near it.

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
## Contact results the fit check reads (see simple_fits).
const FIT_MAX_RESULTS := 512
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
## With paving: the paved collision grid (null without). Its cells are the template's until the
## first re-pave copies them (packed arrays are shared by reference, not copied on write).
var _paved: VoxelGrid
var _paved_owned := false
## Out of the physics space for a batch of shape changes (see begin_batch), and how to return.
var _outside := false
var _return_space := RID()
var _return_sleeping := false
var _return_linear := Vector3.ZERO
var _return_angular := Vector3.ZERO
## Cells changed since the last re-pave, in collision-grid cells: the box [_pave_lo, _pave_hi].
var _pave_lo := Vector3i.MAX
var _pave_hi := Vector3i.MIN


func _init(body: VoxelBody) -> void:
	_body = body


## Whether the body collides with its exact boxes now (not its simple shape).
func is_detailed() -> bool:
	return _detailed


## Sets the mode before the first build (no shapes yet).
func start_detailed(on: bool) -> void:
	_detailed = on


## Switches between the exact boxes and the simple shape. The body leaves the physics space while
## its boxes go on (see begin_batch), so the compound is rebuilt once, not after every box: a
## fridge's 190 boxes took ~3.5 ms one by one.
func set_detailed(on: bool) -> void:
	if on == _detailed:
		return
	_detailed = on
	var stepped_out := _step_out()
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
		_body.request_work()
		_simple_built_at = -100000
		flush()
	if stepped_out:
		# Safe for a resting body to stay asleep: the exact boxes lie inside the simple shape, and
		# going simple waits until that fits (simple_fits).
		_step_in()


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
	var pt := VoxelProfile.begin()
	if _body.freeze:
		rebuild_trimesh(ci, mesh_arrays)
		VoxelProfile.end(&"collision.rebuild", pt)
		return []
	var built := rebuild_boxes(ci, boxes)
	VoxelProfile.end(&"collision.rebuild", pt)
	return built


## The grid collision is built from (paved, if the body paves), and the scale of its cells
## (voxel_size, or the block size).
func _source_grid() -> VoxelGrid:
	if _paved != null:
		flush_paving()
		return _paved
	return _unpaved_grid()


func _unpaved_grid() -> VoxelGrid:
	_body.sync_coarse()
	if _body.coarse == null:
		return _body.grid
	var suppressed := _body.get_suppressed_blocks()
	if suppressed.is_empty():
		return _body.coarse
	# Blocks given to the other side of a cut collide as empty (VoxelBody._share_blocks).
	var grid := VoxelGrid.new(_body.coarse.size)
	var cells := _body.coarse.cells.duplicate()
	for k: int in suppressed:
		cells[k] = 0
	grid.cells = cells
	return grid


## Whether collision comes from its own grid (blocks, paving), not the drawn mesh.
func _has_own_grid() -> bool:
	return _body.coarse != null or _paved != null


#region Paving

## Sets up the paved grid, before the body's first build. `cells`: the paved cells if already
## known (a template's), else they are worked out here.
func init_paving(cells: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	_pave_lo = Vector3i.MAX
	_pave_hi = Vector3i.MIN
	if not _body.collision_pave:
		_paved = null
		return PackedByteArray()
	var src := _unpaved_grid()
	_paved = VoxelGrid.new(src.size)
	_paved_owned = false
	_paved.cells = cells if cells.size() == src.get_volume() else VoxelPaver.pave_all(src)
	return _paved.cells


func is_paving() -> bool:
	return _paved != null


## The paved collision grid, re-paved up to date (null without paving). Read only.
func get_paved_grid() -> VoxelGrid:
	if _paved != null:
		flush_paving()
	return _paved


## Notes a changed voxel (grid coordinates), to re-pave around it before collision is rebuilt.
func note_changed(p: Vector3i) -> void:
	var c := p / _body.collision_cell
	_pave_lo = _pave_lo.min(c)
	_pave_hi = _pave_hi.max(c)


## Re-paves around the cells changed since the last call. Chunks whose paving changed outside
## the ones being rebuilt anyway are queued for a collision rebuild (see VoxelBody).
func flush_paving() -> void:
	if _paved == null or _pave_lo.x > _pave_hi.x:
		return
	var lo := _pave_lo - Vector3i.ONE * VoxelPaver.MAX_GAP
	var hi := _pave_hi + Vector3i.ONE * (VoxelPaver.MAX_GAP + 1)
	_pave_lo = Vector3i.MAX
	_pave_hi = Vector3i.MIN
	if not _paved_owned:
		_paved.cells = _paved.cells.duplicate()
		_paved_owned = true
	var pt := VoxelProfile.begin()
	var changed := VoxelPaver.pave_region(_unpaved_grid(), _paved, lo, hi)
	VoxelProfile.end(&"collision.pave", pt)
	var f := _body.collision_cell
	var chunks: Dictionary[int, bool] = {}
	for idx in changed:
		# Its chunk, and those across a chunk edge it lies on: a trimesh shows the faces of
		# cells on its edge by what lies beyond it.
		var corner := _paved.position_of(idx) * f
		_body.chunks.add_chunks_around(corner, chunks)
		if f > 1:
			_body.chunks.add_chunks_around(corner + Vector3i.ONE * (f - 1), chunks)
	for ci: int in chunks:
		_body.queue_collision(ci)


## Rebuilds chunk ci's collision alone (its mesh is current): after paving changed there.
func rebuild_collision(ci: int) -> void:
	if _body.freeze:
		rebuild_trimesh(ci, [])
	else:
		rebuild_boxes(ci)

#endregion


func _cell_size() -> float:
	return _body.voxel_size * _body.collision_cell


## Chunk ci's region in the collision grid: (origin, extent).
func _region(ci: int) -> Array[Vector3i]:
	var f := _body.collision_cell
	var origin := _body.chunks.origin(ci) / f
	var extent := ((_body.chunks.origin(ci) + _body.chunks.extent(ci) + Vector3i.ONE * (f - 1)) / f) - origin
	return [origin, extent]


## Rebuilds chunk ci's trimesh. mesh_arrays: its drawn mesh. faces: the trimesh if already
## known (a template's). Returns the faces used, for templates to keep.
func rebuild_trimesh(ci: int, mesh_arrays: Array,
		faces := PackedVector3Array()) -> PackedVector3Array:
	var shape := _trimesh[ci]
	if faces.is_empty():
		if _has_own_grid() and _body.get_chunk_count(ci) > 0:
			# Built from the blocks or the paved grid instead of the drawn mesh.
			var region := _region(ci)
			var pt := VoxelProfile.begin()
			mesh_arrays = VoxelChunkMesher.build(_source_grid(), region[0], region[1])
			VoxelProfile.end(&"collision.trimesh_mesh", pt)
		elif _has_own_grid():
			mesh_arrays = []
		if not mesh_arrays.is_empty():
			# The mesh is a triangle soup in voxel units: exactly what the shape takes, scaled below.
			faces = mesh_arrays[Mesh.ARRAY_VERTEX]
	if faces.is_empty():
		if shape != null:
			_body.remove_shape_owner(_trimesh_owner[ci])
			_trimesh[ci] = null
		return faces
	if shape != null:
		# In place: no shape add or remove, so no compound rebuild.
		shape.set_faces(faces)
		return faces
	shape = ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var owner_id := _body.create_shape_owner(_body)
	_body.shape_owner_set_transform(owner_id, Transform3D(Basis.from_scale(Vector3.ONE * _cell_size()), Vector3.ZERO))
	_body.shape_owner_add_shape(owner_id, shape)
	_trimesh[ci] = shape
	_trimesh_owner[ci] = owner_id
	return faces


## Rebuilds chunk ci's boxes (worked out unless given). Returns them.
func rebuild_boxes(ci: int, boxes: Array[Vector3i] = []) -> Array[Vector3i]:
	var old: Dictionary = _boxes[ci]
	var fresh := {}
	var stepped_out := false
	if _body.get_chunk_count(ci) > 0:
		if boxes.is_empty():
			var region := _region(ci)
			var pt := VoxelProfile.begin()
			boxes = VoxelBoxBuilder.build(_source_grid(), region[0], region[1])
			VoxelProfile.end(&"collision.boxes", pt)
		var stepped_out_here := false
		for i in range(0, boxes.size(), 2):
			var key := _box_key(boxes[i], boxes[i + 1])
			if old.has(key):
				fresh[key] = old[key]
				old.erase(key)
				continue
			if _detailed and not stepped_out_here and not _outside:
				# Changing shapes in the space rebuilds the compound each time: several, step out.
				stepped_out_here = _step_out()
			fresh[key] = _add_box(key) if _detailed else -1
			_simple_dirty = true
			_body.request_work()
		stepped_out = stepped_out_here
	if _detailed and not stepped_out and not _outside and old.size() > 1:
		stepped_out = _step_out()
	for key: int in old:
		_simple_dirty = true
		_body.request_work()
		if old[key] >= 0:
			_body.remove_shape_owner(old[key])
	_boxes[ci] = fresh
	if stepped_out:
		_step_in()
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
	# Enough results to get past the shallow touching contacts: a shelf resting on four cut post
	# stumps fills 32 with those alone, and the cans it was about to swallow went unseen.
	var points := _body.get_world_3d().direct_space_state.collide_shape(params, FIT_MAX_RESULTS)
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


## Jolt rebuilds the compound shape after every change while the body is in the physics space
## (each change costs as much as all its shapes: a moving vending machine taking 300 boxes
## spent 150 ms), but defers it while the body is outside. So for many changes the body steps
## outside the space and back (end_batch): one rebuild. This runs before the physics step, and
## the body's motion is put back on its return (_step_in). True when it stepped out.
func begin_batch(chunk_count: int, force := false) -> bool:
	if not force and chunk_count < (BATCH_MIN_CHUNKS if _body.freeze else 1):
		return false
	# A moving body on its simple shape keeps its boxes out of the space: rebuilding them changes
	# nothing there (the simple shape is updated in place), so stepping out would only cost a
	# re-add.
	if not force and not _body.freeze and not _detailed:
		return false
	return _step_out()


func end_batch(stepped_out: bool) -> void:
	flush()
	if stepped_out:
		_step_in()


## Takes the body out of the physics space, remembering how it moved. False if it already is
## out (an outer batch) or not in a space.
func _step_out() -> bool:
	if _outside or not _body.is_inside_tree():
		return false
	var rid := _body.get_rid()
	_return_space = PhysicsServer3D.body_get_space(rid)
	if not _return_space.is_valid():
		return false
	_return_sleeping = _body.sleeping
	_return_linear = _body.linear_velocity
	_return_angular = _body.angular_velocity
	PhysicsServer3D.body_set_space(rid, RID())
	_outside = true
	VoxelProfile.end(&"collision.step_out", VoxelProfile.begin())
	return true


## Puts the body back as it was: in its space, moving as before (or asleep).
func _step_in() -> void:
	if not _outside:
		return
	_outside = false
	var rid := _body.get_rid()
	var pt := VoxelProfile.begin()
	PhysicsServer3D.body_set_space(rid, _return_space)
	VoxelProfile.end(&"collision.step_in", pt)
	if _body.freeze:
		return
	if _return_sleeping:
		_body.sleeping = true
		return
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, _return_linear)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, _return_angular)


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
