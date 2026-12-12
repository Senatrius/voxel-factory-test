class_name ContainerSurface
extends RefCounted
## One surface of a container that things stand on (the inside floor, a shelf, a tray), as a
## map of room in the container's voxels: for each column above the surface, how many empty
## voxels there are before something solid (OPEN when nothing is above), and whether a voxel
## holds it up from below. ContainerContents finds spots for things on it: a footprint fits
## where every column under it has the room, enough of it is held up (every edge row too, so
## nothing hangs over the front of a shelf), and it keeps a voxel of air to the things
## already there.
##
## A surface never changes once built, so every unchanged copy of a container shares the same
## surfaces (see `of`); when a container's voxels change, `patched` makes a copy with only the
## columns over the change worked out again.

## Room of a column with nothing above it (an open shelf, an open chest).
const OPEN := 1 << 20
## Share of a footprint that must rest on voxels (shelves with holes, uneven floors).
const MIN_SUPPORT := 0.4
## Depth (voxels) of the bands along a footprint's edges that must each be held up somewhere.
const EDGE := 2
## Voxels of air kept between neighbours.
const GAP := 1

## Surfaces of unchanged containers, by preset, grid size and voxel count.
static var _shared: Dictionary[String, Array] = {}

## The surface's height: the first layer of empty voxels above it.
var level := 0
var width := 0
var depth := 0
## Empty voxels above the surface, per column (x + z * width).
var room := PackedInt32Array()
## 1 where a voxel holds the column up from below, per column.
var held := PackedByteArray()
## Summed-area table of `held`, (width + 1) x (depth + 1).
var _support := PackedInt32Array()
## Summed-area tables of columns with too little room, by the height asked for.
var _blocked: Dictionary[int, PackedInt32Array] = {}


## The surfaces at these levels of `body`, built from its grid now, or shared with earlier
## copies of the same container while it is unchanged (still as it spawned).
static func of(body: VoxelBody, levels: PackedInt32Array) -> Array[ContainerSurface]:
	var key := ""
	var pristine := body.preset != null and body.template != null and body.solid_count == body.template.solid_count
	if pristine:
		key = "%d:%s:%d:%s" % [body.preset.get_instance_id(), body.grid.size, body.solid_count, levels]
		if _shared.has(key):
			var cached: Array[ContainerSurface] = []
			cached.assign(_shared[key])
			return cached
	var out: Array[ContainerSurface] = []
	for level in levels:
		out.append(build(body.grid, level))
	if pristine:
		_shared[key] = out
	return out


static func build(grid: VoxelGrid, p_level: int) -> ContainerSurface:
	var s := ContainerSurface.new()
	s.level = p_level
	s.width = grid.size.x
	s.depth = grid.size.z
	s.room.resize(s.width * s.depth)
	s.held.resize(s.width * s.depth)
	s._measure(grid, Vector2i.ZERO, Vector2i(s.width - 1, s.depth - 1))
	s._support = s._summed_bytes(s.held)
	return s


## A copy with the columns from `lo` to `hi` (x, z of the cells, inclusive) measured again from
## `grid`. Itself when the change (y from `lo_y` to `hi_y`) lies wholly below the surface.
func patched(grid: VoxelGrid, lo: Vector3i, hi: Vector3i) -> ContainerSurface:
	if hi.y < level - 1:
		return self
	var s := ContainerSurface.new()
	s.level = level
	s.width = width
	s.depth = depth
	s.room = room.duplicate()
	s.held = held.duplicate()
	s._measure(grid, Vector2i(maxi(lo.x, 0), maxi(lo.z, 0)), Vector2i(mini(hi.x, width - 1), mini(hi.z, depth - 1)))
	s._support = s._summed_bytes(s.held)
	return s


## Works out room and held for the columns from lo to hi (x, z, inclusive).
func _measure(grid: VoxelGrid, lo: Vector2i, hi: Vector2i) -> void:
	var cells := grid.cells
	var top := grid.size.y
	var stride_y := grid.stride_y
	for z in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var free := 0
			var y := level
			var idx := grid.index_of(Vector3i(x, y, z))
			while y < top and cells[idx] == VoxelGrid.EMPTY:
				free += 1
				y += 1
				idx += stride_y
			var column := x + z * width
			room[column] = free if y < top else OPEN
			held[column] = 1 if level == 0 or cells[grid.index_of(Vector3i(x, level - 1, z))] != VoxelGrid.EMPTY else 0


## Whether a footprint of `size` (voxels: x, height, z) fits with its corner at (x0, z0), clear
## of the `taken` boxes (voxels, already grown by GAP).
func fits(x0: int, z0: int, size: Vector3i, taken: Array[AABB]) -> bool:
	if x0 < 0 or z0 < 0 or x0 + size.x > width or z0 + size.z > depth:
		return false
	if _sum(_blocked_for(size.y), x0, z0, size.x, size.z) > 0:
		return false
	if _sum(_support, x0, z0, size.x, size.z) < MIN_SUPPORT * size.x * size.z:
		return false
	# Each edge band EDGE voxels deep held up somewhere (a wire rack has gaps a voxel wide).
	var bx := mini(EDGE, size.x)
	var bz := mini(EDGE, size.z)
	if _sum(_support, x0, z0, size.x, bz) == 0 or _sum(_support, x0, z0 + size.z - bz, size.x, bz) == 0 \
			or _sum(_support, x0, z0, bx, size.z) == 0 or _sum(_support, x0 + size.x - bx, z0, bx, size.z) == 0:
		return false
	var box := AABB(Vector3(x0, level, z0), Vector3(size))
	for other in taken:
		if other.intersects(box):
			return false
	return true


## The spot (corner, voxels) that fits nearest to `near` (the corner wanted), or (-1, -1).
func find_nearest(size: Vector3i, taken: Array[AABB], near: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance := INF
	var rings := maxi(width, depth)
	for r in rings + 1:
		if r * r > best_distance:
			break
		for dz in range(-r, r + 1):
			# Only the ring itself: the whole row at its top and bottom, the two ends between.
			var step := 1 if absi(dz) == r else maxi(2 * r, 1)
			for dx in range(-r, r + 1, step):
				var distance := float(dx * dx + dz * dz)
				if distance < best_distance and fits(near.x + dx, near.y + dz, size, taken):
					best = Vector2i(near.x + dx, near.y + dz)
					best_distance = distance
	return best


## The spot packed furthest towards one end along z (`from_low`: the low-z end first) over the
## given corner columns `xs`, or (-1, -1). Columns that reach equally far: the first in `xs`,
## so shuffle them for a random pick, or sort them by preference.
func find_packed(size: Vector3i, taken: Array[AABB], xs: PackedInt32Array, from_low: bool) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_depth := depth
	for x0 in xs:
		for k in mini(best_depth, depth - size.z + 1):
			var z0 := k if from_low else depth - size.z - k
			if fits(x0, z0, size, taken):
				best = Vector2i(x0, z0)
				best_depth = k
				break
	return best


## A random spot that fits, trying `attempts` times, or (-1, -1).
func find_random(size: Vector3i, taken: Array[AABB], attempts: int) -> Vector2i:
	if size.x > width or size.z > depth:
		return Vector2i(-1, -1)
	for i in attempts:
		var spot := Vector2i(randi_range(0, width - size.x), randi_range(0, depth - size.z))
		if fits(spot.x, spot.y, size, taken):
			return spot
	return Vector2i(-1, -1)


## Room in the column under (x, z) voxels, or 0 outside.
func room_at(x: int, z: int) -> int:
	if x < 0 or z < 0 or x >= width or z >= depth:
		return 0
	return room[x + z * width]


func _blocked_for(height: int) -> PackedInt32Array:
	if not _blocked.has(height):
		var low := PackedByteArray()
		low.resize(room.size())
		for column in room.size():
			low[column] = 1 if room[column] < height else 0
		_blocked[height] = _summed_bytes(low)
	return _blocked[height]


## Summed-area table of one value per column.
func _summed_bytes(values: PackedByteArray) -> PackedInt32Array:
	var stride := width + 1
	var table := PackedInt32Array()
	table.resize(stride * (depth + 1))
	for z in depth:
		var row := 0
		var at := (z + 1) * stride + 1
		var column := z * width
		for x in width:
			row += values[column + x]
			table[at + x] = table[at + x - stride] + row
	return table


func _sum(table: PackedInt32Array, x0: int, z0: int, w: int, d: int) -> int:
	var stride := width + 1
	return table[(x0 + w) + (z0 + d) * stride] - table[x0 + (z0 + d) * stride] \
			- table[(x0 + w) + z0 * stride] + table[x0 + z0 * stride]
