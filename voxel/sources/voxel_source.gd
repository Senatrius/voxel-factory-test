@tool
@abstract
class_name VoxelSource
extends Resource
## Something that can produce a voxel grid and its palette, for a VoxelBodyPreset.


## Builds a new grid. Called once per spawn, so each body gets its own copy.
@abstract func build_grid() -> VoxelGrid


@abstract func get_palette() -> PackedColorArray


## How each palette slot ages, for VoxelWeathering.
func get_slot_info() -> VoxelSlotInfo:
	return VoxelSlotInfo.build(null, get_material_map(), get_part_map(), PackedInt32Array())


## Palette index -> VoxelMaterial. Unlisted colours use the body's default material.
func get_material_map() -> Dictionary:
	return {}


## Palette index -> VoxelPart. Colours of one part may span several indices.
func get_part_map() -> Dictionary:
	return {}


## The materials the project's palette gives the slots `used`, with `own` on top (an entry of
## null in `own` means the object's default material).
static func merge_materials(used: PackedInt32Array, own: Dictionary) -> Dictionary:
	var out := {}
	var palette := VoxelPalette.get_project()
	for slot in used:
		if own.has(slot):
			if own[slot] != null:
				out[slot] = own[slot]
		elif palette != null:
			var group := palette.get_group(slot)
			if group != null and group.material != null:
				out[slot] = group.material
	return out


## A model's colours with the project palette's lights in them: a glowing slot's alpha is 1 plus
## its glow (VoxelColors reads it), so it travels with the colour through weathering and bakes.
static func add_glow(colors: PackedColorArray) -> PackedColorArray:
	var palette := VoxelPalette.get_project()
	if palette == null:
		return colors
	var out := colors.duplicate()
	for slot in range(1, out.size()):
		var group := palette.get_group(slot)
		out[slot].a = 1.0 + (group.glow if group != null else 0.0)
	return out
