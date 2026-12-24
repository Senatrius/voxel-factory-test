@tool
class_name VoxelSpawner
extends Marker3D
## Place this in a scene to spawn a VoxelBody from a preset when the game starts; the spawner is
## replaced by the body, which takes its name. In the editor it draws the body's bounds.

@export var preset: VoxelBodyPreset:
	set(value):
		preset = value
		_refresh_preview()
## Freeze the body in place (pieces cut from it still fall).
@export var anchored := false
## Which point of the body sits at the spawner.
@export var pivot := VoxelBodyPreset.Pivot.BOTTOM_CENTER:
	set(value):
		pivot = value
		_refresh_preview()

var _preview: MeshInstance3D


func _ready() -> void:
	if Engine.is_editor_hint():
		_refresh_preview()
		return
	if preset == null:
		push_warning("VoxelSpawner '%s' has no preset." % name)
		return
	spawn.call_deferred()


## Replaces the spawner with a new body. Returns the body.
func spawn() -> VoxelBody:
	var body := preset.create_body()
	body.name = name
	body.anchored = anchored
	var parent := get_parent()
	var placement := global_transform
	# Leave first, so the body can take the spawner's name.
	parent.remove_child(self)
	queue_free()
	return preset.place(body, parent, placement, pivot)


func _refresh_preview() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _preview == null:
		_preview = MeshInstance3D.new()
		add_child(_preview, false, Node.INTERNAL_MODE_FRONT)
	if preset == null or preset.source == null:
		_preview.mesh = null
		return
	_preview.mesh = VoxelPreview.of_preset(preset)
	_preview.scale = Vector3.ONE * preset.voxel_size
	var extent := Vector3(preset.source.build_grid().size) * preset.voxel_size
	_preview.position = -preset.pivot_offset(extent, pivot)
