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


func apply(body: VoxelBody) -> void:
	if scene == null:
		return
	var node: Node3D = scene.instantiate()
	node.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_degrees)), position_voxels * body.voxel_size)
	body.add_child(node)
