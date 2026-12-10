@tool
class_name VoxelModelSource
extends VoxelSource
## A single imported .vox model.

@export var model: VoxelModelData


func build_grid() -> VoxelGrid:
	if model == null:
		push_error("VoxelModelSource has no model.")
		return VoxelGrid.new(Vector3i.ONE)
	return VoxelGrid.from_model_data(model)


func get_palette() -> PackedColorArray:
	return model.palette if model != null else PackedColorArray()
