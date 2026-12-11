class_name Wire
extends Path3D
## A power cable along this path. At runtime it becomes a thin voxel body (from `preset`, whose
## source must be a VoxelPathSource), anchored at both ends, and plugs into the PowerSockets
## nearest its first and last point. It conducts while its voxels still connect end to end: cut
## it with the torch and the power goes.
##
## Draw the path in the editor with its first and last points on sockets of devices
## (within PowerGrid.SNAP_DISTANCE).

## Used when `preset` is empty.
const DEFAULT_PRESET_PATH := "res://data/props/cable.tres"

## The cable's look and scrap value; its source must be a VoxelPathSource.
@export var preset: VoxelBodyPreset

var body: VoxelBody
var _end_cells := PackedInt32Array([-1, -1])
var _conducts := false
var _dirty := true


func _ready() -> void:
	if Engine.is_editor_hint():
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


## True while the cable's voxels still connect its two ends.
func conducts() -> bool:
	if not is_instance_valid(body) or body.is_queued_for_deletion():
		return false
	if _dirty:
		_dirty = false
		_conducts = body.cells_connected(_end_cells[0], _end_cells[1])
	return _conducts


func _build() -> void:
	if preset == null:
		preset = load(DEFAULT_PRESET_PATH)
	var template := preset.source as VoxelPathSource
	if template == null or curve == null or curve.point_count < 2:
		push_warning("Wire '%s' needs a preset with a VoxelPathSource and at least two points." % name)
		return
	var source: VoxelPathSource = template.duplicate()
	source.voxel_size = preset.voxel_size
	source.points = curve.get_baked_points()
	body = preset.create_body(source)
	body.name = "Cable"
	body.anchored = true
	var origin := source.get_origin()
	var grid := body.grid
	_end_cells = PackedInt32Array([grid.index_of(source.first_cell), grid.index_of(source.last_cell)])
	body.pinned_cells = _end_cells
	body.carved.connect(func(_count: int) -> void: _changed())
	body.piece_detached.connect(func(_piece: VoxelBody) -> void: _changed())
	add_child(body)
	body.transform = Transform3D(Basis.IDENTITY, origin)


func _changed() -> void:
	_dirty = true
	PowerGrid.mark_dirty()
