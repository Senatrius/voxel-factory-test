@tool
class_name VoxelScatter
extends Node3D
## Many copies of a few small models (weeds, trees), each kind drawn in one go per patch of
## ground. For looks only: no collision, nothing to cut. Copies are turned and assigned a kind
## at random, the same way every time.

@export var presets: Array[VoxelBodyPreset] = []:
	set(value):
		presets = value
		_queue_rebuild()
@export var points: VoxelScatterPoints:
	set(value):
		points = value
		_queue_rebuild()
## Copies are drawn per square this wide, so those behind the camera are left out (m).
@export var patch_size := 16.0
## Not drawn further away than this; 0 = always (m).
@export var max_distance := 0.0
@export var cast_shadow := true

var _queued := false


func _ready() -> void:
	rebuild()


func rebuild() -> void:
	_queued = false
	for child in get_children(true):
		if child.has_meta(&"scatter"):
			remove_child(child)
			child.queue_free()
	if points == null or presets.is_empty() or presets.has(null):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var patches: Dictionary[Vector3i, Array] = {}
	for point in points.points:
		var kind := rng.randi_range(0, presets.size() - 1)
		var key := Vector3i(floori(point.x / patch_size), kind, floori(point.z / patch_size))
		var turned := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * point.w)
		patches.get_or_add(key, []).append(Transform3D(turned, Vector3(point.x, point.y, point.z)))
	for key: Vector3i in patches:
		_add_patch(key, presets[key.y], patches[key])


func _add_patch(key: Vector3i, preset: VoxelBodyPreset, places: Array) -> void:
	var middle := Vector3((key.x + 0.5) * patch_size, 0.0, (key.z + 0.5) * patch_size)
	var bake := VoxelModelBake.of(preset)
	var size := Vector3(bake.size)
	# The model's corner, under the middle of its foot.
	var corner := Transform3D(Basis.from_scale(Vector3.ONE * preset.voxel_size),
			Vector3(-size.x * 0.5, 0.0, -size.z * 0.5) * preset.voxel_size)
	var copies := MultiMesh.new()
	copies.transform_format = MultiMesh.TRANSFORM_3D
	copies.mesh = bake.mesh
	copies.instance_count = places.size()
	for i in places.size():
		var place: Transform3D = places[i]
		place.origin -= middle
		copies.set_instance_transform(i, place * corner)
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = copies
	instance.material_override = bake.get_material()
	instance.position = middle
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if max_distance > 0.0:
		instance.visibility_range_end = max_distance
		instance.visibility_range_end_margin = max_distance * 0.1
		instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	instance.set_meta(&"scatter", true)
	add_child(instance, false, Node.INTERNAL_MODE_FRONT)


func _queue_rebuild() -> void:
	if is_node_ready() and not _queued:
		_queued = true
		rebuild.call_deferred()
