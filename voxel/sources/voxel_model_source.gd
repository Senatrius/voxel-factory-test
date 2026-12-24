@tool
class_name VoxelModelSource
extends VoxelSource
## A single imported .vox model.

@export var model: VoxelModelData
## Palette slot -> part. A part needs slots nothing else in the model uses: paint it in the twins
## (slot + 128) of the colours around it if it should look the same (see VoxelPalette).
@export var parts: Dictionary[int, VoxelPart] = {}
@export_group("Exceptions to the project palette")
## Palette slot -> what those voxels are made of here, where it isn't what VoxelPalette says.
@export var materials: Dictionary[int, VoxelMaterial] = {}
## Slots weathering leaves untouched here, besides the palette's own clean ones.
@export var protected_indices: PackedInt32Array = PackedInt32Array()


func build_grid() -> VoxelGrid:
	if model == null:
		push_error("VoxelModelSource has no model.")
		return VoxelGrid.new(Vector3i.ONE)
	return VoxelGrid.from_model_data(model)


func get_palette() -> PackedColorArray:
	return add_glow(model.palette) if model != null else PackedColorArray()


func get_slot_info() -> VoxelSlotInfo:
	return VoxelSlotInfo.build(VoxelPalette.get_project(), materials, parts, protected_indices)


func get_material_map() -> Dictionary:
	return merge_materials(model.get_used_slots(), materials) if model != null else {}


func get_part_map() -> Dictionary:
	return parts
