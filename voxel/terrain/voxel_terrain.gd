@tool
class_name VoxelTerrain
extends Node3D
## Ground made of voxel columns, from one picture: each pixel is a column. Static: it can't be
## cut. The node is the middle of the map; north on the picture is -Z.
##
## The map's channels: red, the kind of ground (an index into the palette); green, its tone
## (128 is the kind's own colour); blue, the height in steps, `zero_level` being this node's
## height. The picture is also the colour texture, so columns of one height merge into a few big
## faces however colourful they are.
##
## Meshing a map takes seconds, so the meshes are kept in res://baked/ and remade when the map
## or the sizes change (see VoxelTerrainBake).

enum CollisionMode {
	NONE,    ## None: give the scene a plane or boxes. For ground that is flat but for shallow relief.
	COLUMNS, ## The columns themselves.
}

@export var map: Texture2D:
	set(value):
		map = value
		_queue_rebuild()
@export var palette: VoxelTerrainPalette:
	set(value):
		palette = value
		_queue_rebuild()
## Width of a column (m).
@export var cell_size := 0.08:
	set(value):
		cell_size = value
		_queue_rebuild()
## Height of one step (m).
@export var height_step := 0.02:
	set(value):
		height_step = value
		_queue_rebuild()
@export_range(0, 255) var zero_level := 128:
	set(value):
		zero_level = value
		_queue_rebuild()
## Size of the grain drawn on it (m): the voxels the eye sees.
@export var grain_size := 0.04:
	set(value):
		grain_size = value
		_queue_rebuild()
@export var collision := CollisionMode.NONE
@export var cast_shadow := true

const SHADER := preload("res://voxel/shaders/voxel_terrain.gdshader")

var _queued := false


func _ready() -> void:
	rebuild()


## Size of the map on the ground (m).
func get_extent() -> Vector2:
	return Vector2(map.get_size()) * cell_size if map != null else Vector2.ZERO


## Builds (or loads) the meshes and shows them.
func rebuild() -> void:
	_queued = false
	for child in get_children(true):
		if child.has_meta(&"terrain"):
			remove_child(child)
			child.queue_free()
	if map == null or palette == null:
		return
	var material := _make_material()
	for mesh in VoxelTerrainBake.get_meshes(self):
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.set_meta(&"terrain", true)
		add_child(instance, false, Node.INTERNAL_MODE_FRONT)
		if collision == CollisionMode.COLUMNS and not Engine.is_editor_hint():
			_add_collision(mesh)


func _add_collision(mesh: Mesh) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = mesh.create_trimesh_shape()
	body.add_child(shape)
	body.set_meta(&"terrain", true)
	add_child(body, false, Node.INTERNAL_MODE_FRONT)


func _make_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter(&"map", map)
	material.set_shader_parameter(&"kinds", palette.make_texture())
	material.set_shader_parameter(&"extent", get_extent())
	material.set_shader_parameter(&"cell_size", cell_size)
	material.set_shader_parameter(&"grain_size", grain_size)
	return material


func _queue_rebuild() -> void:
	if is_node_ready() and not _queued:
		_queued = true
		rebuild.call_deferred()
