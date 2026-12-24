class_name VoxelDelta
extends RefCounted
## What is missing from a body compared with what it was made from: how a cut object is saved.
## Bodies only ever lose voxels, so the original plus the list of missing ones is the whole
## body, and a shot-up car costs a few hundred bytes instead of its full grid.
##
## The list is run lengths over the body's box (index order): kept, missing, kept, missing...
## The box is the body's whole grid, or for a piece the part of the original it covers. Cells
## empty in the original count as part of whatever run they are in, which keeps runs few. What
## follows the last run is kept, so an uncut body's list is empty.
##
## Everything here only reads the arrays it is given: safe to run on a worker thread.


## The runs of a body with these cells, whose box starts at `offset` in the original.
static func encode(cells: PackedByteArray, size: Vector3i, offset: Vector3i, original: PackedByteArray,
		original_size: Vector3i) -> PackedInt32Array:
	var runs := PackedInt32Array()
	if size == original_size and cells == original:
		return runs
	var width := size.x
	var missing := false
	var length := 0
	var row_start := 0
	for z in size.z:
		for y in size.y:
			var from := offset.x + (offset.y + y) * original_size.x \
					+ (offset.z + z) * original_size.x * original_size.y
			var was := original.slice(from, from + width)
			var now := cells.slice(row_start, row_start + width)
			row_start += width
			var was_empty := was.count(VoxelGrid.EMPTY) == width
			if was_empty:
				length += width
			elif now == was:
				if missing:
					runs.append(length)
					length = 0
					missing = false
				length += width
			else:
				for x in width:
					if was[x] != VoxelGrid.EMPTY and (now[x] == VoxelGrid.EMPTY) != missing:
						runs.append(length)
						length = 0
						missing = not missing
					length += 1
	if missing:
		runs.append(length)
	return runs


## The grid of a body saved as `runs`: the box of `size` at `offset` of the original, with the
## missing voxels left out. Null if the runs don't fit the box.
static func decode(runs: PackedInt32Array, size: Vector3i, offset: Vector3i, original: VoxelGrid) -> VoxelGrid:
	var end := offset + size
	if mini(mini(offset.x, offset.y), offset.z) < 0 or mini(mini(size.x, size.y), size.z) <= 0 \
			or end.x > original.size.x or end.y > original.size.y or end.z > original.size.z:
		return null
	var grid := VoxelGrid.new(size)
	var whole := _box_of(original.cells, original.size, offset, size)
	if original.has_tags():
		grid.materials = _box_of(original.materials, original.size, offset, size)
		grid.parts = _box_of(original.parts, original.size, offset, size)
	if runs.is_empty():
		grid.cells = whole
		return grid
	var nothing := PackedByteArray()
	nothing.resize(whole.size())
	nothing.fill(VoxelGrid.EMPTY)
	var cells := PackedByteArray()
	var at := 0
	for i in runs.size():
		var length := runs[i]
		if length < 0 or at + length > whole.size():
			return null
		if i % 2 == 0:
			cells.append_array(whole.slice(at, at + length))
		else:
			cells.append_array(nothing.slice(0, length))
		at += length
	cells.append_array(whole.slice(at))
	grid.cells = cells
	return grid


## Grid indices of the voxels that `runs` (of a body's whole grid) say are missing but `grid`
## still has.
static func missing_cells(runs: PackedInt32Array, grid: VoxelGrid) -> PackedInt32Array:
	var out := PackedInt32Array()
	var at := 0
	for i in runs.size():
		if i % 2 == 1:
			for idx in range(at, mini(at + runs[i], grid.cells.size())):
				if grid.cells[idx] != VoxelGrid.EMPTY:
					out.append(idx)
		at += runs[i]
	return out


## A number for the shape of a grid (which cells are solid, more or less: the count per row of
## slabs, not the colours). If a model was changed after a save, its deltas no longer fit it.
static func fingerprint(grid: VoxelGrid) -> int:
	var counts := PackedInt32Array([grid.size.x, grid.size.y, grid.size.z])
	for z in grid.size.z:
		counts.append(grid.cells.slice(z * grid.stride_z, (z + 1) * grid.stride_z).count(VoxelGrid.EMPTY))
	for y in range(0, grid.size.y, 4):
		var from := y * grid.stride_y
		for z in range(0, grid.size.z, 4):
			var row := from + z * grid.stride_z
			counts.append(grid.cells.slice(row, row + grid.stride_y).count(VoxelGrid.EMPTY))
	return hash(counts)


static func _box_of(cells: PackedByteArray, from_size: Vector3i, offset: Vector3i, size: Vector3i) -> PackedByteArray:
	if size == from_size:
		return cells.duplicate()
	var out := PackedByteArray()
	for z in range(offset.z, offset.z + size.z):
		for y in range(offset.y, offset.y + size.y):
			var from := offset.x + y * from_size.x + z * from_size.x * from_size.y
			out.append_array(cells.slice(from, from + size.x))
	return out
