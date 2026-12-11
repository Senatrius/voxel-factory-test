@tool
class_name VoxelPathSource
extends VoxelSource
## A thin line of voxels along a polyline: cables, hoses, thin pipes. The line is face-connected
## (every voxel touches the next one by a face), so cutting it anywhere separates it.
## get_origin() tells where the grid's minimum corner lies in the points' space.

## Points along the line, in meters.
@export var points := PackedVector3Array()
@export var voxel_size := 0.02
@export var color := Color(0.1, 0.1, 0.1)
## What its voxels are made of (palette index 1). Optional.
@export var material: VoxelMaterial

## Cell of the first and last point, in the grid built last (for pinning the ends).
var first_cell := Vector3i.ZERO
var last_cell := Vector3i.ZERO


## Position of the grid's minimum corner in the points' space.
func get_origin() -> Vector3:
	return Vector3(_min_of(_cells())) * voxel_size


func build_grid() -> VoxelGrid:
	var path := _cells()
	var lo := _min_of(path)
	var hi := lo
	for c in path:
		hi = hi.max(c)
	var grid := VoxelGrid.new(hi - lo + Vector3i.ONE)
	for c in path:
		grid.set_cell(c - lo, 1)
	if not path.is_empty():
		first_cell = path[0] - lo
		last_cell = path[path.size() - 1] - lo
	return grid


func get_palette() -> PackedColorArray:
	return PackedColorArray([Color(0, 0, 0, 0), color])


func get_material_map() -> Dictionary:
	return {1: material} if material != null else {}


static func _min_of(cells: Array[Vector3i]) -> Vector3i:
	if cells.is_empty():
		return Vector3i.ZERO
	var lo := cells[0]
	for c in cells:
		lo = lo.min(c)
	return lo


## Cells along the path in order, in absolute voxel coordinates, each a face neighbour of the
## previous one.
func _cells() -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if points.is_empty():
		return out
	var current := _cell_of(points[0])
	out.append(current)
	for i in range(1, points.size()):
		var from := points[i - 1] / voxel_size
		var to := points[i] / voxel_size
		var steps := maxi(ceili(from.distance_to(to) * 4.0), 1)
		for s in range(1, steps + 1):
			var target := Vector3i((from.lerp(to, float(s) / steps)).floor())
			# Walk one axis at a time so consecutive cells share a face.
			while current != target:
				var delta := target - current
				var axis := 0
				if absi(delta.y) > absi(delta[axis]):
					axis = 1
				if absi(delta.z) > absi(delta[axis]):
					axis = 2
				current[axis] += signi(delta[axis])
				out.append(current)
	return out


func _cell_of(point: Vector3) -> Vector3i:
	return Vector3i((point / voxel_size).floor())
