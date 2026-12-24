@tool
class_name AttachSceneFeature
extends PropFeature
## Attaches a scene to the body, so it moves with it: a light, a switch, the logic of a device.
## The scene's root becomes a child of the VoxelBody; scripts in it can use get_parent().

@export var scene: PackedScene
## Where the scene's origin goes, in voxels of the model (x right, y up, z towards the front).
@export var position_voxels := Vector3.ZERO
## Rotation around Y in degrees.
@export var yaw_degrees := 0.0


func get_placements() -> Array[Dictionary]:
	var title := scene.resource_path.get_file().get_basename().capitalize() if scene != null else "Scene"
	return [{"title": title, "property": &"position_voxels", "scene": scene, "yaw_degrees": yaw_degrees}]


func apply(body: VoxelBody) -> void:
	_add(body)


## What the scene's root saves of itself: its save_state(context), if it has one.
func save_state(body: VoxelBody, context: SaveContext) -> Variant:
	for node in find_nodes(body):
		return node.call(&"save_state", context) if node.has_method(&"save_state") else {}
	return null


func load_state(body: VoxelBody, state: Dictionary, context: SaveContext) -> void:
	var node := _add(body)
	if node != null and node.has_method(&"load_state"):
		node.call(&"load_state", state, context)


func _add(body: VoxelBody) -> Node3D:
	if scene == null:
		return null
	var node: Node3D = scene.instantiate()
	node.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_degrees)), position_voxels * body.voxel_size)
	attach(body, node)
	return node
