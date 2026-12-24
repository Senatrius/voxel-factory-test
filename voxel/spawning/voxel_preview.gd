@tool
class_name VoxelPreview
extends RefCounted
## Meshes of props for the editor: what a preset looks like, without making a body.

static var _meshes: Dictionary[String, ArrayMesh] = {}


## A preset's mesh in voxel units (scale it by voxel_size), worn if it has been baked. Shared by
## everything showing the same preset until clear().
static func of_preset(preset: VoxelBodyPreset) -> ArrayMesh:
	if preset == null or preset.source == null:
		return null
	var key := preset.resource_path if preset.resource_path != "" else str(preset.get_instance_id())
	if not _meshes.has(key):
		var worn := get_worn(preset, 0)
		if worn != null:
			_meshes[key] = build(worn.grid, worn.palette)
		else:
			_meshes[key] = build(preset.source.build_grid(), preset.source.get_palette())
	return _meshes[key]


## Forgets the shared meshes (models or presets changed).
static func clear() -> void:
	_meshes.clear()


## A variant from the bake on disk, or null: there is none, or it is of an older model.
static func get_worn(preset: VoxelBodyPreset, variant: int) -> VoxelWeathering.Result:
	var path := preset.get_bake_path()
	if path == "" or not ResourceLoader.exists(path):
		return null
	var bake := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as VoxelWeatheringBake
	if bake == null or variant >= bake.get_variant_count() or bake.key != preset.weathering.fingerprint(preset.source):
		return null
	return VoxelWeathering.Result.new(bake.get_grid(variant), bake.palettes[variant])


## The mesh of a grid with its material, or null if it is empty.
static func build(grid: VoxelGrid, palette: PackedColorArray) -> ArrayMesh:
	var mesh := VoxelChunkMesher.build_mesh(grid)
	if mesh == null:
		return null
	mesh.surface_set_material(0, VoxelColors.build(grid, palette).material_for(Vector3i.ZERO))
	return mesh
