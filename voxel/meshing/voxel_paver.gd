class_name VoxelPaver
extends RefCounted
## Fills small holes for collision ("paving"): grating, perforated sheet, mesh, notches. An empty
## cell is paved when, along at least two axes, it lies in a run of at most MAX_GAP empty cells
## with solid cells at both ends. So a 2 x 2 hole in a sheet closes (both in-plane runs are short
## and bounded), while a long slot, an outline, an inner corner or a cut wider than MAX_GAP stays
## open: one of its runs is long or reaches open space.
##
## Only collision uses the result; the drawn mesh keeps its holes.

const MAX_GAP := 2

const _BIT := [1, 2, 4]
## Masks with two or more axis bits set: short and bounded along two axes.
const _PAVED_MASKS: Array[int] = [3, 5, 6, 7]


## Paves the whole grid. Returns the cells: 1 = solid or paved, 0 = empty.
## Paved cells are 1, the rest keep src's values (non-zero = solid, as the meshers read it).
static func pave_all(src: VoxelGrid) -> PackedByteArray:
	var native := VoxelNativeBridge.get_native()
	if native != null:
		return native.pave_all(src.cells, src.size, MAX_GAP)
	var out := src.cells.duplicate()
	var mask := _scan(src, Vector3i.ZERO, src.size)
	# The region is the whole grid, so mask indices are grid indices. find() runs natively, so
	# this touches only the paved cells.
	for m in _PAVED_MASKS:
		var i := mask.find(m)
		while i != -1:
			out[i] = 1
			i = mask.find(m, i + 1)
	return out


## Re-paves the region [lo, hi) of `paved` (src's paved grid, as pave_all made it) from src.
## Returns the grid indices of the cells whose solidity changed.
static func pave_region(src: VoxelGrid, paved: VoxelGrid, lo: Vector3i, hi: Vector3i) -> PackedInt32Array:
	var native := VoxelNativeBridge.get_native()
	if native != null:
		var result: Array = native.pave_region(src.cells, src.size, paved.cells, lo, hi, MAX_GAP)
		paved.cells = result[0]
		return result[1]
	var out := paved.cells
	var changed := PackedInt32Array()
	lo = lo.max(Vector3i.ZERO)
	hi = hi.min(src.size)
	var extent := hi - lo
	if extent.x <= 0 or extent.y <= 0 or extent.z <= 0:
		return changed
	var mask := _scan(src, lo, hi)
	var cells := src.cells
	var li := 0
	for z in range(lo.z, hi.z):
		for y in range(lo.y, hi.y):
			var gi := lo.x + y * src.stride_y + z * src.stride_z
			for x in range(lo.x, hi.x):
				var value := cells[gi]
				if value == 0 and mask[li] in _PAVED_MASKS:
					value = 1
				if (out[gi] != 0) != (value != 0):
					changed.append(gi)
				out[gi] = value
				gi += 1
				li += 1
	return changed


## Per cell of [lo, hi) (region-local index): one bit per axis along which the cell lies in a
## short empty run bounded by solid cells. lo and hi must lie within the grid.
static func _scan(src: VoxelGrid, lo: Vector3i, hi: Vector3i) -> PackedByteArray:
	var extent := hi - lo
	var cells := src.cells
	var size := src.size
	var strides := Vector3i(1, src.stride_y, src.stride_z)
	var local_strides := Vector3i(1, extent.x, extent.x * extent.y)
	var mask := PackedByteArray()
	mask.resize(extent.x * extent.y * extent.z)

	for axis in 3:
		# The two other axes span the lines; the scan runs along `axis`, reaching MAX_GAP + 1
		# past the region so runs crossing its edge are measured whole.
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		var step := strides[axis]
		var local_step := local_strides[axis]
		var bit: int = _BIT[axis]
		var a_lo := lo[axis]
		var a_hi := hi[axis]
		var scan_lo := maxi(0, a_lo - MAX_GAP - 1)
		var scan_hi := mini(size[axis], a_hi + MAX_GAP + 1)
		for j in range(lo[v], hi[v]):
			for i in range(lo[u], hi[u]):
				var base := i * strides[u] + j * strides[v]
				var local_base := (i - lo[u]) * local_strides[u] + (j - lo[v]) * local_strides[v]
				var last_solid := -1
				var gi := base + scan_lo * step
				for t in range(scan_lo, scan_hi):
					if cells[gi] != 0:
						var gap := t - last_solid - 1
						if last_solid >= 0 and gap > 0 and gap <= MAX_GAP:
							for s in range(maxi(last_solid + 1, a_lo), mini(t, a_hi)):
								var li := local_base + (s - a_lo) * local_step
								mask[li] = mask[li] | bit
						last_solid = t
					gi += step

	return mask
