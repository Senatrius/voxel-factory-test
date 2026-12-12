class_name TakeOutHandle
extends Interactable
## Put on each thing a container holds (ContainerContents): E takes it out.

var holder: ContainerContents


func _init() -> void:
	name = "TakeOut"
	prompt = "Take out"


func _interact(by: Node) -> void:
	if is_instance_valid(holder):
		holder.take(get_parent() as VoxelBody, by as Node3D)
