class_name VoxelBodyLod
extends RefCounted
## Distance detail for small VoxelBodies: up close the voxel meshes, further out a plain box in
## the object's average colour, and beyond that nothing. Distances scale with size, so a box
## replaces an object once it covers about a dozen pixels and it disappears at about two. Boxes
## cast no shadows (a few pixels of shadow are not missed), and tiny bits never do.
##
## Uses Godot's visibility ranges, so the switching costs nothing per frame on the CPU.
## Large bodies are left alone: they are few, and their render groups are cheap already.

## Bodies whose longest side is shorter than this (m) get distance detail.
static var small_below := 0.6
## Voxel meshes up to this many times the longest side away, then the box...
static var detail_per_size := 70.0
## ...until this many times the longest side away.
static var visible_per_size := 400.0
## Limits on those distances (m).
static var min_detail := 6.0
static var max_visible := 200.0
## Bodies whose longest side is shorter than this (m) cast no shadows at all.
static var no_shadow_below := 0.1
## Share of a distance over which things fade instead of popping.
const FADE_SHARE := 0.15

var _body: VoxelBody
var _small := false
var _detail_end := 0.0
var _visible_end := 0.0
var _impostor: MeshInstance3D


func _init(body: VoxelBody) -> void:
	_body = body


## Works out the distances for the body's size. Call once its grid is set.
func setup() -> void:
	var extent := _body.get_extent()
	var size := maxf(extent.x, maxf(extent.y, extent.z))
	_small = size < small_below
	if not _small:
		return
	_detail_end = maxf(size * detail_per_size, min_detail)
	_visible_end = clampf(size * visible_per_size, _detail_end * 2.0, max_visible)


func is_small() -> bool:
	return _small


## Applies the voxel mesh range to one of the body's mesh instances.
func apply(instance: MeshInstance3D) -> void:
	if not _small:
		return
	instance.visibility_range_end = _detail_end
	instance.visibility_range_end_margin = _detail_end * FADE_SHARE
	instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if _body.get_extent()[_body.get_extent().max_axis_index()] < no_shadow_below:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Adds the box that stands in for the body further out.
func add_impostor() -> void:
	if not _small or _impostor != null:
		return
	var extent := _body.get_extent()
	var box := BoxMesh.new()
	box.size = extent
	box.material = _body.colors.impostor_material()
	_impostor = MeshInstance3D.new()
	_impostor.name = "Impostor"
	_impostor.mesh = box
	_impostor.position = extent * 0.5
	_impostor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_impostor.visibility_range_begin = _detail_end
	_impostor.visibility_range_begin_margin = _detail_end * FADE_SHARE
	_impostor.visibility_range_end = _visible_end
	_impostor.visibility_range_end_margin = _visible_end * FADE_SHARE
	_impostor.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	_body.add_child(_impostor)


## Distances in use: (voxel meshes until, visible until), or zero for large bodies.
func get_ranges() -> Vector2:
	return Vector2(_detail_end, _visible_end)
