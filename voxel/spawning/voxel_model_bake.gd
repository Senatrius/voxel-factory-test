@tool
class_name VoxelModelBake
extends Resource
## A preset's model as a finished mesh with its colours, kept on disk: what VoxelModelInstance and
## VoxelScatter draw. A building has millions of cells, and a fixture needs none of them: no
## grid, no parts, nothing to cut. Made by the editor (or a run from it) when it is missing or
## the model, its wear or the palette changed; an exported game takes it as it is.

## Raise when make() makes something else of the same model.
const VERSION := 2
const FOLDER := "res://baked/"

@export var key := ""
@export var mesh: ArrayMesh
@export var size := Vector3i.ZERO
## Palette slot of every cell, and the colours. The textures are made from them on loading: a
## headless run can't read textures back to save them.
@export var cells := PackedByteArray()
@export var palette := PackedColorArray()

static var _bakes: Dictionary[String, VoxelModelBake] = {}

var _colors: VoxelColors


## The bake of a preset saved as its own file. Shared by everything that shows it.
static func of(preset: VoxelBodyPreset) -> VoxelModelBake:
	var path := FOLDER + preset.resource_path.trim_prefix("res://").get_basename() + ".model.res"
	if _bakes.has(path) and not Engine.is_editor_hint():
		return _bakes[path]
	var bake: VoxelModelBake = null
	if ResourceLoader.exists(path):
		bake = load(path) as VoxelModelBake
	if OS.has_feature("editor"):
		var wanted := _key_of(preset)
		if bake == null or bake.key != wanted:
			bake = make(preset)
			bake.key = wanted
			DirAccess.make_dir_recursive_absolute(path.get_base_dir())
			ResourceSaver.save(bake, path, ResourceSaver.FLAG_COMPRESS)
			bake.take_over_path(path)
	elif bake == null:
		push_warning("Model '%s' isn't baked." % path)
		bake = make(preset)
	_bakes[path] = bake
	return bake


static func make(preset: VoxelBodyPreset) -> VoxelModelBake:
	var grid: VoxelGrid
	var painted: PackedColorArray
	var worn := VoxelPreview.get_worn(preset, 0) if preset.weathering != null else null
	if worn != null:
		grid = worn.grid
		painted = worn.palette
	elif preset.weathering != null:
		var template := preset.get_template(0)
		grid = template.grid
		painted = template.palette
	else:
		grid = preset.source.build_grid()
		painted = preset.source.get_palette()
	var out := VoxelModelBake.new()
	out.mesh = VoxelChunkMesher.build_mesh(grid)
	out.cells = grid.cells
	out.palette = painted
	out.size = grid.size
	return out


## What it is drawn with. lit: its painted lights are on.
func get_material(lit := true) -> ShaderMaterial:
	if _colors == null:
		var grid := VoxelGrid.new(size)
		grid.cells = cells
		_colors = VoxelColors.build(grid, palette)
	return _colors.material_for(Vector3i.ZERO, lit)


## Changes with anything the look is made from. From the files, not the voxels: reading those
## takes longer than everything else here.
static func _key_of(preset: VoxelBodyPreset) -> String:
	var parts := PackedStringArray([str(VERSION), str(VoxelWeathering.VERSION)])
	var files: Array[Resource] = [preset, preset.weathering, VoxelPalette.get_project()]
	if preset.source is VoxelModelSource:
		files.append((preset.source as VoxelModelSource).model)
	for file in files:
		if file != null and file.resource_path != "" and FileAccess.file_exists(file.resource_path):
			parts.append(FileAccess.get_md5(file.resource_path))
	return "-".join(parts)
