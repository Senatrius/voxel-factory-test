@tool
class_name VoxelBodyPreset
extends Resource
## Everything needed to spawn one kind of object: its voxels plus its physical and economic
## properties. Used by JunkField; reusable anywhere objects are spawned from code.

@export var display_name := "Scrap"
@export var source: VoxelSource
## Optional procedural wear (rust, grime, chipped paint) applied on top of the source.
@export var weathering: VoxelWeathering
@export var voxel_size := 0.02
@export var density := 7850.0
@export var heat_resistance := 1.0
@export var value_per_kg := 1.0
## Relative chance of being picked by random spawners.
@export var weight := 1.0


## Returns a new, not yet added VoxelBody. Its origin is the grid's minimum corner.
func create_body() -> VoxelBody:
	var body := VoxelBody.new()
	body.name = display_name.to_pascal_case()
	body.display_name = display_name
	body.voxel_size = voxel_size
	body.density = density
	body.heat_resistance = heat_resistance
	body.value_per_kg = value_per_kg
	if weathering != null:
		var weathered := weathering.apply(source)
		body.setup(weathered[0], weathered[1])
	else:
		body.setup(source.build_grid(), source.get_palette())
	return body
