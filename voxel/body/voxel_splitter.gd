class_name VoxelSplitter
extends RefCounted
## Finds pieces that became disconnected after cells were removed. Runs as a resumable job:
## begin() with seeds, then step() with a deadline each frame until it returns true.
##
## A breadth-first flood fill starts from every solid cell next to the removed cells, all
## sharing one queue so the fronts grow at the same pace. Fronts that touch are merged
## (union-find). The search stops as soon as at most one front is still growing; every front
## that ran out of cells before that is a complete, separate piece. That keeps the cost close
## to the size of the small pieces instead of the whole object.
##
## Anchor mode (frozen bodies): cells in the grid's bottom layer (y == 0) are anchors, or the
## given pinned cells instead when there are any (a cable held at both ends). A piece
## that touches an anchor stays in the body; only pieces that do not are returned. Usually the
## normal stopping rule already gives the right answer: if the piece containing the ground had
## been cut off, its front would be the one still growing. Only when a finished front touches
## the ground does the search keep growing the last front, until it finishes (it is floating,
## e.g. a cut-off roof) or reaches an anchor itself.
##
## The grid may be carved between steps. That is safe: removing cells never reconnects
## anything, so a front that finished is still a separate piece. Cells removed meanwhile are
## skipped, and any separation the new removals cause is found by the next job, which is
## seeded from them.

## How many cells to process between deadline checks.
const _CHECK_INTERVAL := 256

enum _Phase { IDLE, SEARCH, COUNT, COLLECT, DONE }

## Reusable visit labels, one per grid cell. A job only trusts labels >= its own base, so the
## buffer never needs clearing.
var _marks := PackedInt32Array()
var _base := 1

var _phase := _Phase.IDLE
var _job_base := 0
var _parent := PackedInt32Array()
var _pending := PackedInt32Array()
var _queue := PackedInt32Array()
var _head := 0
var _live := 0
var _cursor := 0
var _keep_root := -1
var _root_sizes: Dictionary[int, int] = {}
var _groups: Dictionary[int, Array] = {}
var _result: Array[PackedInt32Array] = []
var _anchor_mode := false
## Pinned cells (grid index -> true); empty means the bottom layer anchors.
var _pins: Dictionary[int, bool] = {}
## Per front: reached an anchor cell.
var _anchored := PackedByteArray()
var _finished_anchored := false
var _live_root := -1


func is_running() -> bool:
	return _phase != _Phase.IDLE and _phase != _Phase.DONE


## Starts a job. seeds: grid indices of cells next to the removal (empty or duplicate ones are
## fine). pins: in anchor mode, the anchor cells; empty for the bottom layer.
func begin(grid: VoxelGrid, seeds: PackedInt32Array, anchor_mode := false,
		pins: Dictionary[int, bool] = {}) -> void:
	var native := VoxelNativeBridge.get_native()
	if native != null:
		# Fast enough to finish at once (a whole object's flood fill is about a millisecond).
		_result.assign(native.split(grid.cells, grid.size, seeds, anchor_mode, PackedInt32Array(pins.keys())))
		_phase = _Phase.DONE
		return
	var cells := grid.cells
	if _marks.size() != cells.size():
		_marks = PackedInt32Array()
		_marks.resize(cells.size())
		_base = 1
	var seed_count := seeds.size()
	if _base > 0x7fffffff - seed_count - 1:
		_marks.fill(0)
		_base = 1

	_job_base = _base
	_base += seed_count
	_parent = PackedInt32Array()
	_parent.resize(seed_count)
	_pending = PackedInt32Array()
	_pending.resize(seed_count)
	_queue = PackedInt32Array()
	_head = 0
	_live = 0
	_anchor_mode = anchor_mode
	_pins = pins
	_anchored = PackedByteArray()
	_anchored.resize(seed_count)
	_finished_anchored = false
	_live_root = -1
	_cursor = 0
	_keep_root = -1
	_root_sizes.clear()
	_groups.clear()
	_result = []

	for g in seed_count:
		_parent[g] = g
		var s := seeds[g]
		if cells[s] == 0 or _marks[s] >= _job_base:
			continue
		_marks[s] = _job_base + g
		_queue.append(s)
		_pending[g] = 1
		_live += 1

	_phase = _Phase.SEARCH if _live >= 2 else _Phase.DONE


## Works until the deadline (Time.get_ticks_usec() value). Returns true when the result is ready.
func step(grid: VoxelGrid, deadline_usec: int) -> bool:
	if _phase == _Phase.SEARCH:
		if not _search(grid, deadline_usec):
			return false
		_start_grouping()
	if _phase == _Phase.COUNT:
		if not _count(deadline_usec):
			return false
		_phase = _Phase.COLLECT
		_cursor = 0
	if _phase == _Phase.COLLECT:
		if not _collect(grid, deadline_usec):
			return false
		for root: int in _groups:
			if not _groups[root].is_empty():
				_result.append(PackedInt32Array(_groups[root]))
		_groups.clear()
		_phase = _Phase.DONE
	return _phase == _Phase.DONE or _phase == _Phase.IDLE


## Returns the pieces that must leave the body and resets the job.
func take_result() -> Array[PackedInt32Array]:
	var result := _result
	_result = []
	_queue = PackedInt32Array()
	_phase = _Phase.IDLE
	return result


@warning_ignore("integer_division")
func _search(grid: VoxelGrid, deadline_usec: int) -> bool:
	var cells := grid.cells
	var sx := grid.size.x
	var sy := grid.size.y
	var sz := grid.size.z
	var stride_y := grid.stride_y
	var stride_z := grid.stride_z
	var base := _job_base
	var neighbours := PackedInt32Array()
	neighbours.resize(6)
	var budget := _CHECK_INTERVAL
	var pinned := not _pins.is_empty()

	while _head < _queue.size() and _should_continue():
		budget -= 1
		if budget == 0:
			budget = _CHECK_INTERVAL
			if Time.get_ticks_usec() >= deadline_usec:
				return false

		var cell := _queue[_head]
		_head += 1
		var g := _find(_marks[cell] - base)
		_pending[g] -= 1

		# Carved away since it was queued: nothing to expand.
		if cells[cell] != 0:
			var z := cell / stride_z
			var rem := cell - z * stride_z
			var y := rem / stride_y
			var x := rem - y * stride_y
			if _anchor_mode and (_pins.has(cell) if pinned else y == 0):
				_anchored[g] = 1
			var n := 0
			if x > 0:
				neighbours[n] = cell - 1
				n += 1
			if x + 1 < sx:
				neighbours[n] = cell + 1
				n += 1
			if y > 0:
				neighbours[n] = cell - stride_y
				n += 1
			if y + 1 < sy:
				neighbours[n] = cell + stride_y
				n += 1
			if z > 0:
				neighbours[n] = cell - stride_z
				n += 1
			if z + 1 < sz:
				neighbours[n] = cell + stride_z
				n += 1

			for k in n:
				var nb := neighbours[k]
				if cells[nb] == 0:
					continue
				var m := _marks[nb]
				if m < base:
					_marks[nb] = base + g
					_queue.append(nb)
					_pending[g] += 1
					continue
				var h := _find(m - base)
				if h != g:
					# Two growing fronts met: same piece. A finished front can never be reached
					# again (it would have reached this front first), so h is still live.
					_parent[h] = g
					_pending[g] += _pending[h]
					_pending[h] = 0
					_anchored[g] = _anchored[g] | _anchored[h]
					_live -= 1

		if _pending[g] == 0:
			_live -= 1
			if _anchored[g] != 0:
				_finished_anchored = true
			_live_root = -1
	return true


func _should_continue() -> bool:
	if _live >= 2:
		return true
	if _live == 0 or not _anchor_mode or not _finished_anchored:
		return false
	if _live_root < 0:
		for g in _parent.size():
			if _parent[g] == g and _pending[g] > 0:
				_live_root = g
				break
	return _anchored[_live_root] == 0


func _start_grouping() -> void:
	# If one front is still growing it is the main body: keep it, collect the finished ones.
	# If everything finished, the whole body was visited: count sizes first and keep the largest.
	# In anchor mode, finished fronts that reached an anchor stay too (see _collect).
	_cursor = 0
	var any_live := false
	var any_anchored := false
	for g in _parent.size():
		if _parent[g] == g:
			if _pending[g] > 0:
				_keep_root = g
				any_live = true
			if _anchored[g] != 0:
				any_anchored = true
	_phase = _Phase.COLLECT if any_live or any_anchored else _Phase.COUNT


func _count(deadline_usec: int) -> bool:
	var budget := _CHECK_INTERVAL
	while _cursor < _queue.size():
		budget -= 1
		if budget == 0:
			budget = _CHECK_INTERVAL
			if Time.get_ticks_usec() >= deadline_usec:
				return false
		var root := _find(_marks[_queue[_cursor]] - _job_base)
		_root_sizes[root] = _root_sizes.get(root, 0) + 1
		_cursor += 1
	var keep_size := -1
	for root: int in _root_sizes:
		if _root_sizes[root] > keep_size:
			keep_size = _root_sizes[root]
			_keep_root = root
	return true


func _collect(grid: VoxelGrid, deadline_usec: int) -> bool:
	var cells := grid.cells
	var budget := _CHECK_INTERVAL
	while _cursor < _queue.size():
		budget -= 1
		if budget == 0:
			budget = _CHECK_INTERVAL
			if Time.get_ticks_usec() >= deadline_usec:
				return false
		var cell := _queue[_cursor]
		_cursor += 1
		if cells[cell] == 0:
			continue
		var root := _find(_marks[cell] - _job_base)
		if root == _keep_root or _anchored[root] != 0:
			continue
		if not _groups.has(root):
			_groups[root] = []
		_groups[root].append(cell)
	return true


func _find(i: int) -> int:
	var root := i
	while _parent[root] != root:
		root = _parent[root]
	while _parent[i] != root:
		var next := _parent[i]
		_parent[i] = root
		i = next
	return root
