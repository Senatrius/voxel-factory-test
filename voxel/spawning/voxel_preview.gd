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
	const STEP := 16
	var parts: Array[Array] = []
	for z in range(0, grid.size.z, STEP):
		for y in range(0, grid.size.y, STEP):
			for x in range(0, grid.size.x, STEP):
				var origin := Vector3i(x, y, z)
				var arrays := VoxelChunkMesher.build(grid, origin, (grid.size - origin).min(Vector3i.ONE * STEP))
				if not arrays.is_empty():
					parts.append(arrays)
	var joined := VoxelChunkMesher.join(parts)
	if joined.is_empty():
		return null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, joined, [], {}, VoxelChunkMesher.FORMAT)
	mesh.surface_set_material(0, VoxelColors.build(grid, palette).material_for(Vector3i.ZERO))
	return mesh
