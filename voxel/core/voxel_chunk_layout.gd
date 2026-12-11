class_name VoxelChunkLayout
extends RefCounted
## How a grid is cut into SIZE^3 chunks: chunk indices, origins, extents and neighbours.
## One per body; the heat field and the piece builder use the same layout.

const SIZE := 16
## log2(SIZE), and SIZE - 1: chunk and local coordinates with shifts and masks in hot loops.
const SHIFT := 4
const MASK := 15
## Cells per chunk.
const VOLUME := SIZE * SIZE * SIZE

## Grid size in cells, and in chunks.
var grid_size: Vector3i
var dims: Vector3i
var count: int


func _init(p_grid_size: Vector3i) -> void:
	grid_size = p_grid_size
	dims = (grid_size + Vector3i.ONE * (SIZE - 1)) / SIZE
	count = dims.x * dims.y * dims.z


## Index of the chunk at chunk coordinates c.
func index(c: Vector3i) -> int:
	return c.x + c.y * dims.x + c.z * dims.x * dims.y


## Index of the chunk holding grid cell p.
func index_of_cell(p: Vector3i) -> int:
	return (p.x >> SHIFT) + (p.y >> SHIFT) * dims.x + (p.z >> SHIFT) * dims.x * dims.y


## Grid coordinates of the chunk's minimum corner.
@warning_ignore("integer_division")
func origin(ci: int) -> Vector3i:
	var plane := dims.x * dims.y
	var z := ci / plane
	var rem := ci - z * plane
	var y := rem / dims.x
	return Vector3i(rem - y * dims.x, y, z) * SIZE


## Size of the chunk in cells (smaller than SIZE along the grid's far edges).
func extent(ci: int) -> Vector3i:
	return (grid_size - origin(ci)).min(Vector3i.ONE * SIZE)


## Adds the chunk holding p, and every neighbour chunk whose face p touches, to `out`.
## Those are the chunks whose meshes can change when p is removed.
func add_chunks_around(p: Vector3i, out: Dictionary[int, bool]) -> void:
	var c := Vector3i(p.x >> SHIFT, p.y >> SHIFT, p.z >> SHIFT)
	var l := Vector3i(p.x & MASK, p.y & MASK, p.z & MASK)
	out[index(c)] = true
	for axis in 3:
		if l[axis] == 0 and c[axis] > 0:
			var n := c
			n[axis] -= 1
			out[index(n)] = true
		elif l[axis] == MASK and c[axis] + 1 < dims[axis]:
			var n := c
			n[axis] += 1
			out[index(n)] = true


## Index of cell p inside its chunk, in x-fastest order (0 .. VOLUME - 1).
static func local_index(p: Vector3i) -> int:
	return (p.x & MASK) + ((p.y & MASK) << SHIFT) + ((p.z & MASK) << (SHIFT * 2))


## Inverse of local_index, relative to the chunk origin.
static func local_position(li: int) -> Vector3i:
	return Vector3i(li & MASK, (li >> SHIFT) & MASK, li >> (SHIFT * 2))
