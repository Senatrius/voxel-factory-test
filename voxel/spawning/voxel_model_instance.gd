@tool
class_name VoxelModelInstance
extends MeshInstance3D
## Draws a preset's model, worn and lit like any body of it, as a plain mesh: for fixtures that
## are never cut, moved or saved. It has no collision; give the scene simple shapes where things
## can touch it. The mesh is in voxels from the model's corner: scale the node by the voxel size and
## put it where that corner goes.

@export var preset: VoxelBodyPreset:
	set(value):
		preset = value
		_refresh()
## Whether its painted lights are on.
@export var lit := true:
	set(value):
		lit = value
		_refresh()


func _ready() -> void:
	_refresh()


func _refresh() -> void:
	if not is_node_ready():
		return
	mesh = null
	if preset == null or preset.source == null:
		return
	if Engine.is_editor_hint():
		mesh = VoxelPreview.of_preset(preset)
	else:
		var template := preset.get_template(0)
		if not template.meshes.has("whole"):
			template.meshes["whole"] = VoxelChunkMesher.build_mesh(template.grid)
		mesh = template.meshes["whole"]
		material_override = template.colors.material_for(Vector3i.ZERO, lit)


func _validate_property(property: Dictionary) -> void:
	# Made from the preset: not saved with the scene.
	if property.name in ["mesh", "material_override"]:
		property.usage = PROPERTY_USAGE_NONE
