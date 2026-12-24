@tool
class_name VoxelBodyPreset
extends Resource
## One kind of voxel object: its voxels (source plus optional weathering) and its physical
## properties. VoxelSpawner, spawn tables and code all create bodies from presets.
## Games extend it with their own data (see ScrapPreset).
##
## Weathered variants are baked to disk (bake(), saved under res://baked/ beside the preset's
## path), so the game loads them instead of weathering at start-up. Editor runs re-bake a preset
## whose model, settings or weathering style changed; Project > Tools > Bake Voxel Weathering
## bakes them all. Each variant becomes a VoxelSpawnTemplate the first time it is needed, and
## every copy starts from it.

## Which point of the body goes at the placement origin. ORIGIN: the preset's origin_voxels
## (a modular piece's reference point, e.g. a catwalk's deck centre).
enum Pivot { MIN_CORNER, BOTTOM_CENTER, CENTER, ORIGIN }

## Name shown to the player.
@export var display_name := "Scrap"
@export var source: VoxelSource
## Optional procedural wear (rust, grime, chipped paint) applied on top of the source.
@export var weathering: VoxelWeathering
## Edge length of one voxel in meters.
@export var voxel_size := 0.02
## The point (in voxels of the model, from its minimum corner) placed at the placement origin
## with Pivot.ORIGIN: for modular pieces that must line up on a grid.
@export var origin_voxels := Vector3.ZERO
## Kilograms per cubic meter of voxel volume.
@export var density := 7850.0
## How hard it is to cut and melt (1 = thin sheet). See VoxelBody.heat_resistance.
@export var heat_resistance := 1.0
## Collision block size in voxels (see VoxelBody.collision_cell): 2 or 4 for lattices and mesh.
@export_enum("1:1", "2:2", "4:4") var collision_cell := 1
## Copies collide with small holes filled (see VoxelBody.collision_pave): grating, perforated
## shelves, stairs.
@export var collision_pave := false
## How copies collide while they move (see VoxelBody.collision_detail).
@export var collision_detail := VoxelBody.CollisionDetail.SIMPLE
## Copies ignore heat and carving (see VoxelBody.indestructible).
@export var indestructible := false

const BAKE_FOLDER := "res://baked/"

## Variant -> template; made on first use.
var _templates: Dictionary[int, VoxelSpawnTemplate] = {}
## The baked variants, once loaded (null: none usable, weather at runtime).
var _bake: VoxelWeatheringBake
var _bake_checked := false


## Returns a new body that is not in the tree yet. Its origin is the grid's minimum corner.
## source_override: build from this source instead of `source` (e.g. a cable along a path made
## at runtime), keeping everything else; such bodies are built from scratch, not a template.
## variant: which weathered variant (< 0: a random one).
func create_body(source_override: VoxelSource = null, variant := -1) -> VoxelBody:
	var body := _new_body()
	if source_override != null:
		var grid := source_override.build_grid()
		var palette := source_override.get_palette()
		if weathering != null:
			var weathered := weathering.weather(grid, palette, weathering.seed_for(0),
					source_override.get_slot_info())
			grid = weathered.grid
			palette = weathered.palette
		var own := VoxelSpawnTemplate.new(grid, palette, source_override)
		body.setup(own.copy_grid(), palette, own.tags, own.colors)
		body.original = own
		return body
	var template := get_template(variant if variant >= 0 else randi() % get_variant_count())
	var copy := template.copy_grid()
	var tags := template.tags.copy() if template.tags != null else null
	body.setup(copy, template.palette, tags, template.colors)
	body.template = template
	body.original = template
	return body


## A body with part of the voxels of `original` (one of this preset's templates, or a body's
## `original`): `grid` is the box of it that starts at `offset`. For rebuilding cut bodies and
## pieces from a save. tags: shared by pieces of one object; null makes new ones.
func create_partial_body(original: VoxelSpawnTemplate, grid: VoxelGrid, offset := Vector3i.ZERO,
		tags: VoxelTags = null) -> VoxelBody:
	var body := _new_body()
	if tags == null and original.tags != null:
		tags = original.tags.copy()
	body.setup(grid, original.palette, tags, original.colors)
	body.color_offset = offset
	body.original = original
	return body


func _new_body() -> VoxelBody:
	var body := VoxelBody.new()
	body.name = display_name.to_pascal_case()
	body.preset = self
	body.voxel_size = voxel_size
	body.density = density
	body.heat_resistance = heat_resistance
	body.collision_cell = collision_cell
	body.collision_pave = collision_pave
	body.collision_detail = collision_detail
	body.indestructible = indestructible
	return body


## Which variant `body` was made as (create_body), or -1 (not from a template of this preset).
func variant_of(body: VoxelBody) -> int:
	if body.template == null:
		return -1
	for variant: int in _templates:
		if _templates[variant] == body.template:
			return variant
	return -1


## The extent (m) of copies of a variant, without making one.
func get_variant_extent(variant: int) -> Vector3:
	return Vector3(get_template(variant).grid.size) * voxel_size


## How many different looks copies of this preset can have.
func get_variant_count() -> int:
	return weathering.variants if weathering != null else 1


## What copies of a variant start from (made on first use; see VoxelSpawnTemplate).
func get_template(variant: int) -> VoxelSpawnTemplate:
	if not _templates.has(variant):
		var weathered := _weathered(variant)
		var template := VoxelSpawnTemplate.new(weathered.grid, weathered.palette, source)
		# Weathering only recolours, so every variant paves the same: pave once per preset.
		if collision_pave and collision_cell == 1:
			for other: VoxelSpawnTemplate in _templates.values():
				if not other.paved_cells.is_empty():
					template.paved_cells = other.paved_cells
					break
		template.variant = variant
		_templates[variant] = template
	return _templates[variant]


## Creates a body and places it under parent. placement: where the pivot point goes, and the
## body's rotation.
func spawn(parent: Node, placement: Transform3D, pivot := Pivot.BOTTOM_CENTER) -> VoxelBody:
	return place(create_body(), parent, placement, pivot)


## Adds a body made by create_body() to parent and moves its pivot point to placement.
func place(body: VoxelBody, parent: Node, placement: Transform3D, pivot := Pivot.BOTTOM_CENTER) -> VoxelBody:
	add_at(body, parent, placement * Transform3D(Basis.IDENTITY, -pivot_offset(body.get_extent(), pivot)))
	_on_placed(body)
	return body


## Adds a body to parent where it belongs (world transform of its corner). It is put there before
## it enters the tree: added first and moved after, the physics engine sees it at the parent's
## origin, and one made kinematic in the same frame (a can seated on its shelf) sweeps from there
## to its place at hundreds of m/s, through whatever lies in between.
static func add_at(body: VoxelBody, parent: Node, at: Transform3D) -> void:
	var space := parent as Node3D
	body.transform = space.global_transform.affine_inverse() * at if space != null else at
	parent.add_child(body, true)


## Does the work of creating bodies up front (loading baked variants, making templates), e.g.
## while loading, instead of on the first spawn of each variant.
func prewarm() -> void:
	if source == null:
		return
	for variant in get_variant_count():
		get_template(variant)


## Where this preset's bake lives, or "" if it has none (presets not saved as their own file).
func get_bake_path() -> String:
	if weathering == null or resource_path.is_empty() or resource_path.contains("::"):
		return ""
	return BAKE_FOLDER + resource_path.trim_prefix("res://").get_basename() + ".weathering.res"


## Weathers every variant and saves them to get_bake_path(). Editor only (writes res://).
func bake() -> Error:
	var path := get_bake_path()
	if path.is_empty() or source == null:
		return ERR_UNAVAILABLE
	var data := VoxelWeatheringBake.new()
	data.key = weathering.fingerprint(source)
	var grid := source.build_grid()
	data.size = grid.size
	for variant in weathering.variants:
		var weathered := weathering.weather(grid, source.get_palette(), weathering.seed_for(variant),
				source.get_slot_info())
		data.cells.append(weathered.grid.cells)
		data.palettes.append(weathered.palette)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err := ResourceSaver.save(data, path, ResourceSaver.FLAG_COMPRESS)
	if err == OK:
		_bake = data
		_bake_checked = true
	return err


## Bakes every preset saved under `folder` (default: the whole project but addons). Returns
## how many were baked.
static func bake_all(folder := "res://") -> int:
	var baked := 0
	for path in _preset_files(folder):
		var preset := load(path) as VoxelBodyPreset
		if preset != null and not preset.get_bake_path().is_empty() and preset.bake() == OK:
			baked += 1
	return baked


## Variant `variant` of the source, weathered: from the bake when there is a current one.
func _weathered(variant: int) -> VoxelWeathering.Result:
	if weathering == null:
		return VoxelWeathering.Result.new(source.build_grid(), source.get_palette())
	_check_bake()
	if _bake != null and variant < _bake.get_variant_count():
		return VoxelWeathering.Result.new(_bake.get_grid(variant), _bake.palettes[variant])
	return weathering.weather(source.build_grid(), source.get_palette(), weathering.seed_for(variant),
			source.get_slot_info())


## Loads the bake once. In editor runs, a missing or out-of-date bake is redone and saved; in
## an exported game it is used as it is (or, if missing, variants are weathered at runtime).
func _check_bake() -> void:
	if _bake_checked:
		return
	_bake_checked = true
	var path := get_bake_path()
	if path.is_empty():
		return
	if ResourceLoader.exists(path):
		_bake = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as VoxelWeatheringBake
	if not OS.has_feature("editor"):
		if _bake == null:
			push_warning("No baked weathering for %s; weathering at runtime." % resource_path)
		return
	if _bake == null or _bake.key != weathering.fingerprint(source) \
			or _bake.get_variant_count() != weathering.variants:
		_bake = null
		if bake() != OK:
			push_warning("Could not bake weathering for %s." % resource_path)


static func _preset_files(folder: String) -> PackedStringArray:
	var out := PackedStringArray()
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() == "tres" and ResourceLoader.exists(folder.path_join(file)):
			out.append(folder.path_join(file))
	for dir in DirAccess.get_directories_at(folder):
		if dir.begins_with(".") or dir == "addons" or folder.path_join(dir) == BAKE_FOLDER.trim_suffix("/"):
			continue
		out.append_array(_preset_files(folder.path_join(dir)))
	return out


## Called after a body made from this preset was placed in the tree. Override to add what comes
## with it, like the contents of a container.
func _on_placed(_body: VoxelBody) -> void:
	pass


## The pivot's position relative to the minimum corner of this preset's bodies, for bounds of
## the given extent.
func pivot_offset(extent: Vector3, pivot: Pivot) -> Vector3:
	if pivot == Pivot.ORIGIN:
		return origin_voxels * voxel_size
	return pivot_point(extent, pivot)


## The pivot's position relative to the minimum corner, for bounds of the given extent
## (ORIGIN needs the preset: see pivot_offset).
static func pivot_point(extent: Vector3, pivot: Pivot) -> Vector3:
	match pivot:
		Pivot.BOTTOM_CENTER:
			return Vector3(extent.x * 0.5, 0.0, extent.z * 0.5)
		Pivot.CENTER:
			return extent * 0.5
		_:
			return Vector3.ZERO
