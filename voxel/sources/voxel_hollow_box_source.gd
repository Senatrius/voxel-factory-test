@tool
class_name VoxelHollowBoxSource
extends VoxelSource
## Procedural closed box with solid walls, e.g. a crate or safe. Handy for tests.

@export var size := Vector3i(20, 40, 30)
@export_range(1, 16) var wall_thickness := 2
@export var color := Color(0.32, 0.36, 0.3)
## Second colour for a stripe around the box, so cuts and pieces are easy to read.
@export var trim_color := Color(0.75, 0.55, 0.15)
@export var solid := false


@warning_ignore("integer_division")
func build_grid() -> VoxelGrid:
	var grid := VoxelGrid.new(size)
	var t := wall_thickness
	var stripe_lo := size.y / 2 - 1
	for z in size.z:
		for y in size.y:
			for x in size.x:
				var wall := solid or x < t or y < t or z < t \
						or x >= size.x - t or y >= size.y - t or z >= size.z - t
				if wall:
					grid.set_cell(Vector3i(x, y, z), 2 if y >= stripe_lo and y <= stripe_lo + 2 else 1)
	return grid


func get_palette() -> PackedColorArray:
	var palette := PackedColorArray()
	palette.resize(3)
	palette[1] = color
	palette[2] = trim_color
	return palette
