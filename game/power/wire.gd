@tool
class_name Wire
extends Path3D
## A power cable along this path, routed in straight runs with 90 degree turns, like a cable an
## electrician laid. Plugs into the PowerSockets nearest its first and last point and conducts
## while every run is intact: cut it anywhere with the torch and the power goes.
##
## The path's points are where it goes; between two points that don't line up on one axis
## (of this node's space) a corner is added, moving along the axes in `corner_order`. Handles
## are ignored. The editor draws the routed cable over the path.
##
## At runtime each straight run becomes its own thin voxel body from `preset` (whose source must
## be a VoxelPathSource), anchored and pinned at both ends, on the CABLES physics layer: nothing
## collides with it, but the torch and grab see it. A piece cut loose from the middle drops onto
## the WORLD layer and falls like any scrap. One body per run keeps long routed cables cheap: a
## body's grid spans its bounding box, and a straight run's box is one voxel thick.
##
## Whatever is drawn below `ground_height` is buried: it has no body, can't be cut or blasted and
## always conducts; get_buried_route() reports it (for a scanner). Where the cable comes up out
## of the ground a steel gland plate marks the spot; the part above it (the riser up to a socket)
## is an ordinary run, so give vital buried lines an indestructible preset (armoured cable).

## Used when `preset` is empty.
const DEFAULT_PRESET_PATH := "res://data/props/cable.tres"
const PREVIEW_COLOR := Color(1.0, 0.55, 0.1)
const PREVIEW_BURIED_COLOR := Color(0.25, 0.55, 1.0)
## The plate where a cable goes into the ground.
const GLAND_SIZE := Vector3(0.09, 0.012, 0.09)
const GLAND_COLOR := Color(0.3, 0.31, 0.32)

## Which axes a corner moves along first, between two points that don't line up.
enum CornerOrder { X_Z_Y, Z_X_Y, Y_X_Z, Y_Z_X }
## Axis indices per CornerOrder.
const AXIS_ORDERS: Array[Array] = [[0, 2, 1], [2, 0, 1], [1, 0, 2], [1, 2, 0]]

## The cable's look and scrap value; its source must be a VoxelPathSource.
@export var preset: VoxelBodyPreset
@export var corner_order := CornerOrder.X_Z_Y:
	set(value):
		corner_order = value
		_update_preview()
## Height of the ground in this node's space: the cable is buried wherever it runs below it.
@export var ground_height := 0.0:
	set(value):
		ground_height = value
		_update_preview()

static var _gland_mesh: BoxMesh

## The runs' bodies, in order along the cable.
var _bodies: Array[VoxelBody] = []
var _originals: Array[VoxelSpawnTemplate] = []
## Per run: grid indices of its first and last cell.
var _run_ends: Array[PackedInt32Array] = []
## Buried stretches, as pairs of points in this node's space.
var _buried: Array[PackedVector3Array] = []
var _built := false
var _conducts := false
var _dirty := true
var _preview: MeshInstance3D


func _ready() -> void:
	if Engine.is_editor_hint():
		if not curve_changed.is_connected(_update_preview):
			curve_changed.connect(_update_preview)
		_update_preview()
		return
	_build()
	PowerGrid.register_wire(self)


func _exit_tree() -> void:
	if not Engine.is_editor_hint():
		PowerGrid.unregister_wire(self)


## World position of end 0 (the path's first point) or end 1 (its last point).
func get_end(which: int) -> Vector3:
	var index := 0 if which == 0 else curve.point_count - 1
	return global_transform * curve.get_point_position(index)


## The routed cable as world points: the ends and every corner.
func get_route() -> PackedVector3Array:
	var out := PackedVector3Array()
	for point in route(_control_points(), corner_order):
		out.append(global_transform * point)
	return out


## A world point `fraction` (0..1) of the way along the routed cable.
func get_route_point(fraction: float) -> Vector3:
	var points := get_route()
	var length := 0.0
	for i in range(1, points.size()):
		length += points[i - 1].distance_to(points[i])
	var left := clampf(fraction, 0.0, 1.0) * length
	for i in range(1, points.size()):
		var step := points[i - 1].distance_to(points[i])
		if left <= step and step > 0.0:
			return points[i - 1].lerp(points[i], left / step)
		left -= step
	return points[points.size() - 1] if not points.is_empty() else global_position


## The buried stretches of the cable, each a pair of world points (start, end).
func get_buried_route() -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	for pair in _buried:
		out.append(PackedVector3Array([global_transform * pair[0], global_transform * pair[1]]))
	return out


## The plates where the cable goes into the ground.
func get_glands() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for child in get_children():
		if child is MeshInstance3D and child.name.begins_with("Gland"):
			out.append(child)
	return out


## The bodies of the cable's runs above ground (empty in the editor).
func get_bodies() -> Array[VoxelBody]:
	return _bodies.duplicate()


## What the voxels of each run came from (as get_bodies(), but kept when a run is gone).
func get_run_originals() -> Array[VoxelSpawnTemplate]:
	return _originals


## True while every run above ground still connects its two ends (buried stretches always do).
func conducts() -> bool:
	if _dirty:
		_dirty = false
		_conducts = _built
		for i in _bodies.size():
			var body := _bodies[i]
			if not is_instance_valid(body) or body.is_queued_for_deletion() \
					or not body.cells_connected(_run_ends[i][0], _run_ends[i][1]):
				_conducts = false
				break
	return _conducts


## The points with corners added so that consecutive points differ along one axis only, moving
## along the axes in `order` (in the points' own space).
static func route(points: PackedVector3Array, order: CornerOrder) -> PackedVector3Array:
	var axes: Array = AXIS_ORDERS[order]
	var out := PackedVector3Array()
	if points.is_empty():
		return out
	out.append(points[0])
	for i in range(1, points.size()):
		var current := out[out.size() - 1]
		var target := points[i]
		for axis in axes:
			if not is_equal_approx(current[axis], target[axis]):
				current[axis] = target[axis]
				out.append(current)
	return out


func _control_points() -> PackedVector3Array:
	var points := PackedVector3Array()
	if curve != null:
		for i in curve.point_count:
			points.append(curve.get_point_position(i))
	return points


func _build() -> void:
	if preset == null:
		preset = load(DEFAULT_PRESET_PATH)
	var template := preset.source as VoxelPathSource
	if template == null or curve == null or curve.point_count < 2:
		push_warning("Wire '%s' needs a preset with a VoxelPathSource and at least two points." % name)
		return
	var size := preset.voxel_size
	# Corners as cells of a grid aligned with this node, so the runs line up voxel for voxel.
	var corners: Array[Vector3i] = []
	for point in route(_control_points(), corner_order):
		var cell := Vector3i((point / size).floor())
		if corners.is_empty() or corners[corners.size() - 1] != cell:
			corners.append(cell)
	if corners.size() == 1:
		corners.append(corners[0])
	var ground := roundi(ground_height / size)
	for i in range(1, corners.size()):
		var from := corners[i - 1]
		var to := corners[i]
		# Every run after the first starts one cell past the corner it shares with the last one.
		if i > 1:
			from += (to - from).sign()
		_add_leg(template, from, to, size, ground)
	_built = true


## One straight leg from cell `from` to `to`: above ground a run, below it buried, and split
## where it goes through the ground (cells with y below `ground` are underground).
func _add_leg(template: VoxelPathSource, from: Vector3i, to: Vector3i, size: float, ground: int) -> void:
	var from_up := from.y >= ground
	var to_up := to.y >= ground
	if from_up and to_up:
		_add_run(template, from, to, size)
		return
	if not from_up and not to_up:
		_add_buried(from, to, size)
		return
	# Only a vertical leg can go through the ground: below is buried, the riser above is a run.
	var low := to if from_up else from
	var above := Vector3i(low.x, ground, low.z)
	_add_buried(low, Vector3i(low.x, ground - 1, low.z), size)
	if from_up:
		_add_run(template, from, above, size)
	else:
		_add_run(template, above, to, size)
	_add_gland(Vector3((float(low.x) + 0.5) * size, ground * size, (float(low.z) + 0.5) * size))


func _add_buried(from: Vector3i, to: Vector3i, size: float) -> void:
	_buried.append(PackedVector3Array([(Vector3(from) + Vector3.ONE * 0.5) * size, (Vector3(to) + Vector3.ONE * 0.5) * size]))


func _add_gland(at: Vector3) -> void:
	if _gland_mesh == null:
		_gland_mesh = BoxMesh.new()
		_gland_mesh.size = GLAND_SIZE
		var material := StandardMaterial3D.new()
		material.albedo_color = GLAND_COLOR
		material.metallic = 0.6
		material.roughness = 0.5
		_gland_mesh.material = material
	var gland := MeshInstance3D.new()
	gland.name = "Gland%d" % get_glands().size()
	gland.mesh = _gland_mesh
	gland.position = at + Vector3.UP * GLAND_SIZE.y * 0.5
	add_child(gland)


func _add_run(template: VoxelPathSource, from: Vector3i, to: Vector3i, size: float) -> void:
	var source: VoxelPathSource = template.duplicate()
	source.voxel_size = size
	source.points = PackedVector3Array([(Vector3(from) + Vector3.ONE * 0.5) * size, (Vector3(to) + Vector3.ONE * 0.5) * size])
	var body := preset.create_body(source)
	body.name = "Run%d" % _bodies.size()
	body.anchored = true
	body.collision_layer = PhysicsLayers.CABLES
	body.collision_mask = 0
	var grid := body.grid
	var ends := PackedInt32Array([grid.index_of(source.first_cell), grid.index_of(source.last_cell)])
	body.pinned_cells = ends
	body.carved.connect(func(_count: int) -> void: _changed())
	body.piece_detached.connect(_on_piece_detached)
	add_child(body)
	body.transform = Transform3D(Basis.IDENTITY, source.get_origin())
	_bodies.append(body)
	_originals.append(body.original)
	_run_ends.append(ends)


## A piece cut loose from a run is scrap: it collides with the world like everything else.
func _on_piece_detached(piece: VoxelBody) -> void:
	piece.collision_layer = PhysicsLayers.WORLD
	piece.collision_mask = PhysicsLayers.WORLD
	_changed()


func _changed() -> void:
	_dirty = true
	PowerGrid.mark_dirty()


## Editor only: draws the routed cable, since the path's own line ignores the corners: orange
## above ground, blue where it is buried.
func _update_preview() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _preview == null:
		_preview = MeshInstance3D.new()
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.vertex_color_use_as_albedo = true
		material.no_depth_test = true
		_preview.material_override = material
		add_child(_preview, false, Node.INTERNAL_MODE_FRONT)
	var points := route(_control_points(), corner_order)
	if points.size() < 2:
		_preview.mesh = null
		return
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in range(1, points.size()):
		var a := points[i - 1]
		var b := points[i]
		var cut := a
		if (a.y < ground_height) != (b.y < ground_height):
			cut = a.lerp(b, (ground_height - a.y) / (b.y - a.y))
		for piece in [[a, cut], [cut, b]]:
			if piece[0].is_equal_approx(piece[1]):
				continue
			var middle: Vector3 = (piece[0] + piece[1]) * 0.5
			mesh.surface_set_color(PREVIEW_BURIED_COLOR if middle.y < ground_height else PREVIEW_COLOR)
			mesh.surface_add_vertex(piece[0])
			mesh.surface_add_vertex(piece[1])
	mesh.surface_end()
	_preview.mesh = mesh
