class_name VoxelSplitter
extends RefCounted
## Finds pieces that became disconnected after cells were removed.
##
## A breadth-first flood fill starts from every solid cell next to the removed cells, all
## sharing one queue so the fronts grow at the same pace. Fronts that touch are merged
## (union-find). The search stops as soon as at most one front is still growing; every
## front that ran out of cells before that is a complete, separate piece. That keeps the
## cost close to the size of the small pieces instead of the whole object.

## Reusable visit labels, one per grid cell. A run only trusts labels >= its own base, so the
## buffer never needs clearing.
var _marks := PackedInt32Array()
var _base := 1


## seeds: grid indices of solid cells adjacent to the removal.
## Returns the cell index lists of pieces that must leave the body. When the whole body was
## visited, the largest piece stays and every other piece is returned.
@warning_ignore("integer_division")
func find_detached(grid: VoxelGrid, seeds: PackedInt32Array) -> Array[PackedInt32Array]:
	var result: Array[PackedInt32Array] = []
	var cells := grid.cells
	var volume := cells.size()
	if _marks.size() != volume:
		_marks = PackedInt32Array()
		_marks.resize(volume)
		_base = 1

	var seed_count := seeds.size()
	if seed_count < 2:
		return result
	if _base > 0x7fffffff - seed_count - 1:
		_marks.fill(0)
		_base = 1

	var base := _base
	_base += seed_count

	var parent := PackedInt32Array()
	var pending := PackedInt32Array()
	parent.resize(seed_count)
	pending.resize(seed_count)
	var queue := PackedInt32Array()
	var live := 0

	for g in seed_count:
		parent[g] = g
		var s := seeds[g]
		if cells[s] == 0 or _marks[s] >= base:
			# Duplicate or empty seed: fold into nothing.
			parent[g] = -1
			continue
		_marks[s] = base + g
		queue.append(s)
		pending[g] = 1
		live += 1

	if live < 2:
		return result

	var size := grid.size
	var stride_y := grid.stride_y
	var stride_z := grid.stride_z
	var head := 0
	var neighbours := PackedInt32Array()
	neighbours.resize(6)

	while live > 1 and head < queue.size():
		var cell := queue[head]
		head += 1
		var g := _find(parent, _marks[cell] - base)
		pending[g] -= 1

		var z := cell / stride_z
		var rem := cell - z * stride_z
		var y := rem / stride_y
		var x := rem - y * stride_y
		var n := 0
		if x > 0:
			neighbours[n] = cell - 1
			n += 1
		if x + 1 < size.x:
			neighbours[n] = cell + 1
			n += 1
		if y > 0:
			neighbours[n] = cell - stride_y
			n += 1
		if y + 1 < size.y:
			neighbours[n] = cell + stride_y
			n += 1
		if z > 0:
			neighbours[n] = cell - stride_z
			n += 1
		if z + 1 < size.z:
			neighbours[n] = cell + stride_z
			n += 1

		for k in n:
			var nb := neighbours[k]
			if cells[nb] == 0:
				continue
			var m := _marks[nb]
			if m < base:
				_marks[nb] = base + g
				queue.append(nb)
				pending[g] += 1
				continue
			var h := _find(parent, m - base)
			if h != g:
				# Two growing fronts met: same piece. A finished front can never be reached
				# again (it would have reached this front first), so h is always still live.
				parent[h] = g
				pending[g] += pending[h]
				pending[h] = 0
				live -= 1

		if pending[g] == 0:
			live -= 1

	# Group visited cells by root. Roots with pending == 0 are complete pieces.
	var groups: Dictionary[int, Array] = {}
	for i in queue.size():
		var cell := queue[i]
		var root := _find(parent, _marks[cell] - base)
		if not groups.has(root):
			groups[root] = []
		groups[root].append(cell)

	var finished: Array[int] = []
	for root: int in groups:
		if pending[root] == 0:
			finished.append(root)

	if finished.size() == groups.size():
		# Everything was visited: keep the largest piece.
		var keep := -1
		var keep_size := -1
		for root in finished:
			var count: int = groups[root].size()
			if count > keep_size:
				keep_size = count
				keep = root
		finished.erase(keep)

	for root in finished:
		result.append(PackedInt32Array(groups[root]))
	return result


static func _find(parent: PackedInt32Array, i: int) -> int:
	var root := i
	while parent[root] != root:
		root = parent[root]
	while parent[i] != root:
		var next := parent[i]
		parent[i] = root
		i = next
	return root
