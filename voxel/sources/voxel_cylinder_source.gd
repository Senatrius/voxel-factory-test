@tool
class_name VoxelCylinderSource
extends VoxelSource
## Procedural hollow cylinder standing on Y: cans, pipes, barrels, tanks.

## Outer radius in voxels.
@export_range(1, 64) var radius := 4
@export_range(1, 256) var height := 10
@export_range(1, 16) var wall_thickness := 1
@export var cap_bottom := true
@export var cap_top := true
@export var color := Color(0.55, 0.56, 0.6)
## Rings around the cylinder at these heights (fractions 0..1), like barrel hoops.
@export var bands: PackedFloat32Array = PackedFloat32Array()
@export var band_color := Color(0.3, 0.3, 0.32)


func build_grid() -> VoxelGrid:
	var size := Vector3i(radius * 2, height, radius * 2)
	var grid := VoxelGrid.new(size)
	var center := Vector2(radius, radius)
	var outer2 := float(radius * radius)
	var inner := float(radius - wall_thickness)
	var inner2 := inner * inner
	var band_rows: Dictionary[int, bool] = {}
	for b in bands:
		band_rows[clampi(roundi(b * (height - 1)), 0, height - 1)] = true
	for z in size.z:
		for x in size.x:
			var d2 := (Vector2(x + 0.5, z + 0.5) - center).length_squared()
			if d2 > outer2:
				continue
			var in_wall := d2 >= inner2
			for y in height:
				var cap := (cap_bottom and y < wall_thickness) or (cap_top and y >= height - wall_thickness)
				if in_wall or cap:
					grid.set_cell(Vector3i(x, y, z), 2 if in_wall and band_rows.has(y) else 1)
	return grid


func get_palette() -> PackedColorArray:
	var palette := PackedColorArray()
	palette.resize(3)
	palette[1] = color
	palette[2] = band_color
	return palette
