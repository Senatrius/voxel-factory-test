@tool
class_name VoxelSpawner
extends Marker3D
## Place this in a scene to spawn a VoxelBody at runtime. In the editor it draws the bounds.
## The spawner itself is replaced by the body when the game starts.

@export var source: VoxelSource:
	set(value):
		source = value
		_refresh_preview()
@export var voxel_size := 0.03:
	set(value):
		voxel_size = value
		_refresh_preview()
@export var density := 7850.0
@export var heat_resistance := 1.0
@export var anchored := false
## Put the origin at the bottom centre instead of the minimum corner.
@export var pivot_bottom_center := true:
	set(value):
		pivot_bottom_center = value
		_refresh_preview()

var _preview: MeshInstance3D


func _ready() -> void:
	if Engine.is_editor_hint():
		_refresh_preview()
		return
	if source == null:
		push_warning("VoxelSpawner '%s' has no source." % name)
		return
	spawn.call_deferred()


func spawn() -> VoxelBody:
	var grid := source.build_grid()
	var body := VoxelBody.new()
	body.name = name
	body.voxel_size = voxel_size
	body.density = density
	body.heat_resistance = heat_resistance
	body.anchored = anchored
	body.setup(grid, source.get_palette())
	var corner := Vector3.ZERO
	if pivot_bottom_center:
		var extent := Vector3(grid.size) * voxel_size
		corner = Vector3(-extent.x * 0.5, 0.0, -extent.z * 0.5)
	var target := global_transform * Transform3D(Basis.IDENTITY, corner)
	var parent := get_parent()
	parent.remove_child(self)
	parent.add_child(body)
	body.global_transform = target
	queue_free()
	return body


func _refresh_preview() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _preview == null:
		_preview = MeshInstance3D.new()
		add_child(_preview, false, Node.INTERNAL_MODE_FRONT)
	if source == null:
		_preview.mesh = null
		return
	# Only the bounds are previewed; building the full mesh in the editor is not worth it here.
	var grid := source.build_grid()
	var extent := Vector3(grid.size) * voxel_size
	var box := BoxMesh.new()
	box.size = extent
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.6, 0.1, 0.25)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	box.material = material
	_preview.mesh = box
	_preview.position = Vector3(0.0, extent.y * 0.5, 0.0) if pivot_bottom_center else extent * 0.5
