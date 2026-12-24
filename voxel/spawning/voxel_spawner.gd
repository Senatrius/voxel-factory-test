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


## Replaces the spawner with a new body. Returns the body (null if it was cancelled).
func spawn() -> VoxelBody:
	if not is_inside_tree():
		return null
	var body := preset.create_body()
	body.name = name
	body.anchored = anchored
	body.spawner_path = get_level_path()
	var parent := get_parent()
	var placement := global_transform
	cancel()
	return preset.place(body, parent, placement, pivot)


## Takes the spawner away without spawning anything (what it makes comes from a save, or is
## gone for good). Its name is free at once.
func cancel() -> void:
	get_parent().remove_child(self)
	queue_free()


## Its path from the root of the level it was placed in: the same every time the level loads,
## so it names what it spawns in a save.
func get_level_path() -> NodePath:
	return owner.get_path_to(self) if owner != null else NodePath()


## The transform a body made here gets: its corner, with the pivot at the spawner.
func get_body_transform(extent: Vector3) -> Transform3D:
	return global_transform * Transform3D(Basis.IDENTITY, -preset.pivot_offset(extent, pivot))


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
