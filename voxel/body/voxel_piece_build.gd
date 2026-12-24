class_name VoxelPieceBuild
extends RefCounted
## A piece the splitter found, prepared over several frames while its cells still belong to the
## source body: find bounds, copy cells into a new grid, build the new body's chunks, then mesh
## the source chunks along the cut against a copy of the source grid without the piece. The
## source body hands it over in one cheap step once phase is READY (see VoxelBody._commit_piece).

enum Phase { BOUNDS, COPY, BUILD, PREVIEW, PREMESH, READY }

const _CHECK_INTERVAL := 256

## Source grid indices of the piece.
var cells: PackedInt32Array
var phase := Phase.BOUNDS
## A chunk of something shattered: about convex, so it collides as its simple shape from the start
## instead of exactly for a moment (dozens at once would cost a lot).
var is_chunk := false
## Too small to simulate: the source just deletes the cells.
var is_slag := false
var lo := Vector3i.ZERO
var hi := Vector3i.ZERO
## The new body, built outside the tree until the hand-over.
var body: VoxelBody
## What the copy took from the source, so the hand-over does not have to walk the cells again.
var source_chunk_delta: Dictionary[int, int] = {}
## Source collision block index -> voxels of the piece in it (sources with collision_cell > 1).
var source_coarse_delta: Dictionary[int, int] = {}
var sum_delta := Vector3i.ZERO
var count := 0
## Voxels taken from the source per material slot and part slot (when the source has tags).
var material_delta := PackedInt32Array()
var part_delta := PackedInt32Array()
## Source chunk index -> mesh arrays for that chunk after the piece is gone ([] = empty chunk).
var source_prebuilt: Dictionary[int, Array] = {}

var _cursor := 0
var _new_cells := PackedByteArray()
var _new_materials := PackedByteArray()
var _new_parts := PackedByteArray()
var _preview_cells := PackedByteArray()
var _preview: VoxelGrid
var _premesh_keys: Array[int] = []


func _init(p_cells: PackedInt32Array) -> void:
	cells = p_cells
	is_slag = cells.size() < VoxelBody.MIN_PIECE_VOXELS
	lo = Vector3i(1 << 30, 1 << 30, 1 << 30)
	hi = -lo


## Works until the deadline. Returns true when the piece is READY.
func step(source: VoxelBody, deadline_usec: int) -> bool:
	if phase == Phase.BOUNDS and not is_slag and VoxelNativeBridge.is_available():
		# Bounds, copy and counts in one native call: no need to spread them over frames.
		_copy_native(source)
		phase = Phase.BUILD
	if phase == Phase.BOUNDS:
		if not _find_bounds(source.grid, deadline_usec):
			return false
		if is_slag:
			phase = Phase.READY
			return true
		lo = align(lo, source)
		_create_body(source)
		phase = Phase.COPY
	if phase == Phase.COPY:
		if not _copy(source, deadline_usec):
			return false
		body.grid.cells = _new_cells
		_new_cells = PackedByteArray()
		if source.tags != null:
			body.grid.materials = _new_materials
			body.grid.parts = _new_parts
			_new_materials = PackedByteArray()
			_new_parts = PackedByteArray()
		body.mark_all_dirty()
		phase = Phase.BUILD
	if phase == Phase.BUILD:
		if not body.rebuild_dirty_step(deadline_usec):
			return false
		_cursor = 0
		var native := VoxelNativeBridge.get_native()
		if native != null:
			_preview_cells = native.cleared(source.grid.cells, cells)
			_cursor = cells.size()
		else:
			_preview_cells = source.grid.cells.duplicate()
		phase = Phase.PREVIEW
	if phase == Phase.PREVIEW:
		if not _clear_preview(deadline_usec):
			return false
		_preview = VoxelGrid.new(source.grid.size)
		_preview.cells = _preview_cells
		_preview_cells = PackedByteArray()
		_premesh_keys.assign(source_chunk_delta.keys())
		_cursor = 0
		phase = Phase.PREMESH
	if phase == Phase.PREMESH:
		if not _premesh(source, deadline_usec):
			return false
		_preview = null
		phase = Phase.READY
	return true


func _clear_preview(deadline_usec: int) -> bool:
	var budget := _CHECK_INTERVAL
	while _cursor < cells.size():
		budget -= 1
		if budget == 0:
			budget = _CHECK_INTERVAL
			if Time.get_ticks_usec() >= deadline_usec:
				return false
		_preview_cells[cells[_cursor]] = VoxelGrid.EMPTY
		_cursor += 1
	return true


func _premesh(source: VoxelBody, deadline_usec: int) -> bool:
	while _cursor < _premesh_keys.size():
		if Time.get_ticks_usec() >= deadline_usec:
			return false
		var ci := _premesh_keys[_cursor]
		_cursor += 1
		if source.get_chunk_count(ci) - source_chunk_delta[ci] <= 0:
			source_prebuilt[ci] = []
		else:
			source_prebuilt[ci] = source.build_chunk_arrays(_preview, ci)
	return true


@warning_ignore("integer_division")
func _find_bounds(grid: VoxelGrid, deadline_usec: int) -> bool:
	var stride_y := grid.stride_y
	var stride_z := grid.stride_z
	var budget := _CHECK_INTERVAL
	while _cursor < cells.size():
		budget -= 1
		if budget == 0:
			budget = _CHECK_INTERVAL
			if Time.get_ticks_usec() >= deadline_usec:
				return false
		var idx := cells[_cursor]
		_cursor += 1
		var z := idx / stride_z
		var rem := idx - z * stride_z
		var y := rem / stride_y
		var p := Vector3i(rem - y * stride_y, y, z)
		lo = lo.min(p)
		hi = hi.max(p)
	_cursor = 0
	return true


## A piece's grid corner on its source's block grid (collision_cell > 1), so their collision
## blocks line up and a block cut through can be given to one side (VoxelBody._commit_piece).
static func align(corner: Vector3i, source: VoxelBody) -> Vector3i:
	if source.coarse == null:
		return corner
	return (corner / source.collision_cell) * source.collision_cell


func _copy_native(source: VoxelBody) -> void:
	var src := source.grid
	var tagged := source.tags != null
	var native := VoxelNativeBridge.get_native()
	var out: Dictionary = native.copy_piece(src.cells, src.size, src.materials, src.parts, cells,
			source.collision_cell if source.coarse != null else 1,
			source.tags.materials.size() if tagged else 0, source.tags.parts.size() if tagged else 0)
	lo = out.lo
	hi = out.hi
	var grid := VoxelGrid.new(hi - lo + Vector3i.ONE)
	body = source.create_piece_body()
	if is_chunk:
		body.start_simple()
	body.begin_offline_build(grid, source.palette, source.tags, source.colors, source.color_offset + lo)
	body.grid.cells = out.cells
	if tagged:
		body.grid.materials = out.materials
		body.grid.parts = out.parts
		material_delta = out.material_delta
		part_delta = out.part_delta
	source_chunk_delta.assign(out.chunk_delta)
	source_coarse_delta.assign(out.coarse_delta)
	sum_delta = out.sum
	count = out.count
	body.count_all()
	body.mark_all_dirty()


func _create_body(source: VoxelBody) -> void:
	var grid := VoxelGrid.new(hi - lo + Vector3i.ONE)
	_new_cells = PackedByteArray()
	_new_cells.resize(grid.get_volume())
	if source.tags != null:
		_new_materials = PackedByteArray()
		_new_materials.resize(grid.get_volume())
		_new_parts = PackedByteArray()
		_new_parts.resize(grid.get_volume())
		material_delta.resize(source.tags.materials.size())
		part_delta.resize(source.tags.parts.size())
	body = source.create_piece_body()
	if is_chunk:
		body.start_simple()
	body.begin_offline_build(grid, source.palette, source.tags, source.colors, source.color_offset + lo)


## Takes a cell that was removed from the source after it was copied back out of the deltas.
## idx and p: its index and position in the source grid; ci: its source chunk.
func uncount(idx: int, p: Vector3i, ci: int, source_grid: VoxelGrid, source_coarse: VoxelGrid = null,
		cell := 1) -> void:
	source_chunk_delta[ci] -= 1
	if source_coarse != null:
		source_coarse_delta[source_coarse.index_of(p / cell)] -= 1
	sum_delta -= p
	count -= 1
	if not material_delta.is_empty():
		material_delta[source_grid.materials[idx]] -= 1
		part_delta[source_grid.parts[idx]] -= 1


@warning_ignore("integer_division")
func _copy(source: VoxelBody, deadline_usec: int) -> bool:
	var src := source.grid
	var src_cells := src.cells
	var stride_y := src.stride_y
	var stride_z := src.stride_z
	var dst_stride_y := body.grid.stride_y
	var dst_stride_z := body.grid.stride_z
	var tagged := source.tags != null
	var src_materials := src.materials
	var src_parts := src.parts
	var budget := _CHECK_INTERVAL
	var source_coarse := source.coarse
	var coarse_cell := source.collision_cell
	while _cursor < cells.size():
		budget -= 1
		if budget == 0:
			budget = _CHECK_INTERVAL
			if Time.get_ticks_usec() >= deadline_usec:
				return false
		var idx := cells[_cursor]
		_cursor += 1
		var value := src_cells[idx]
		if value == VoxelGrid.EMPTY:
			continue
		var z := idx / stride_z
		var rem := idx - z * stride_z
		var y := rem / stride_y
		var p := Vector3i(rem - y * stride_y, y, z)
		var local := p - lo
		var dst := local.x + local.y * dst_stride_y + local.z * dst_stride_z
		_new_cells[dst] = value
		if tagged:
			var m := src_materials[idx]
			var part := src_parts[idx]
			_new_materials[dst] = m
			_new_parts[dst] = part
			material_delta[m] += 1
			part_delta[part] += 1
			body.count_cell(local, m, part)
		else:
			body.count_cell(local)
		var ci := source.chunks.index_of_cell(p)
		source_chunk_delta[ci] = source_chunk_delta.get(ci, 0) + 1
		if source_coarse != null:
			var k := source_coarse.index_of(p / coarse_cell)
			source_coarse_delta[k] = source_coarse_delta.get(k, 0) + 1
		sum_delta += p
		count += 1
	return true
