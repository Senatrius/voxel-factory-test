@tool
class_name VoxelBodyPreset
extends Resource
## One kind of voxel object: its voxels (source plus optional weathering) and its physical
## properties. VoxelSpawner, spawn tables and code all create bodies from presets.
## Games extend it with their own data (see ScrapPreset).

## Which point of the body's bounds goes at the placement origin.
enum Pivot { MIN_CORNER, BOTTOM_CENTER, CENTER }

## Name shown to the player.
@export var display_name := "Scrap"
@export var source: VoxelSource
## Optional procedural wear (rust, grime, chipped paint) applied on top of the source.
@export var weathering: VoxelWeathering
## Edge length of one voxel in meters.
@export var voxel_size := 0.02
## Kilograms per cubic meter of voxel volume.
@export var density := 7850.0
## How hard it is to cut and melt (1 = thin sheet). See VoxelBody.heat_resistance.
@export var heat_resistance := 1.0


## Returns a new body that is not in the tree yet. Its origin is the grid's minimum corner.
## source_override: build from this source instead of `source` (e.g. a cable along a path made
## at runtime), keeping everything else.
func create_body(source_override: VoxelSource = null) -> VoxelBody:
	var from := source_override if source_override != null else source
	var body := VoxelBody.new()
	body.name = display_name.to_pascal_case()
	body.preset = self
	body.voxel_size = voxel_size
	body.density = density
	body.heat_resistance = heat_resistance
	var grid: VoxelGrid
	var palette: PackedColorArray
	var colors: VoxelColors = null
	if weathering != null:
		var weathered := weathering.apply(from)
		grid = weathered.grid
		palette = weathered.palette
		colors = weathered.colors
	else:
		grid = from.build_grid()
		palette = from.get_palette()
	body.setup(grid, palette, VoxelTags.tag(grid, from), colors)
	return body


## Creates a body and places it under parent. placement: where the pivot point goes, and the
## body's rotation.
func spawn(parent: Node, placement: Transform3D, pivot := Pivot.BOTTOM_CENTER) -> VoxelBody:
	return place(create_body(), parent, placement, pivot)


## Adds a body made by create_body() to parent and moves its pivot point to placement.
func place(body: VoxelBody, parent: Node, placement: Transform3D, pivot := Pivot.BOTTOM_CENTER) -> VoxelBody:
	parent.add_child(body, true)
	body.global_transform = placement * Transform3D(Basis.IDENTITY, -pivot_point(body.get_extent(), pivot))
	_on_placed(body)
	return body


## Does the slow work of creating bodies (weathering every variant) now, e.g. while loading.
func prewarm() -> void:
	if weathering != null and source != null:
		weathering.prewarm(source)


## Called after a body made from this preset was placed in the tree. Override to add what comes
## with it, like the contents of a container.
func _on_placed(_body: VoxelBody) -> void:
	pass


## The pivot's position relative to the minimum corner, for bounds of the given extent.
static func pivot_point(extent: Vector3, pivot: Pivot) -> Vector3:
	match pivot:
		Pivot.BOTTOM_CENTER:
			return Vector3(extent.x * 0.5, 0.0, extent.z * 0.5)
		Pivot.CENTER:
			return extent * 0.5
		_:
			return Vector3.ZERO
