class_name VoxelTags
extends RefCounted
## Materials and parts of one spawned object, shared by every piece cut from it.
## Slot 0 means "none": the body's default material, or not part of any part.
## Per-cell slots live in VoxelGrid.materials and VoxelGrid.parts.

var materials: Array[VoxelMaterial] = [null]
var parts: Array[VoxelPart] = [null]
## Voxel count of each part when spawned, for integrity.
var part_original := PackedInt32Array([0])


## Reads the material and part maps of a source and tags `grid` (whose cells are laid out like
## the source's). Returns null if the source defines neither.
static func tag(grid: VoxelGrid, source: VoxelSource) -> VoxelTags:
	var material_map := source.get_material_map()
	var part_map := source.get_part_map()
	if material_map.is_empty() and part_map.is_empty():
		return null
	var tags := VoxelTags.new()
	var material_slot: Dictionary[int, int] = {}
	var part_slot: Dictionary[int, int] = {}
	for index: int in material_map:
		var material: VoxelMaterial = material_map[index]
		var slot := tags.materials.find(material)
		if slot < 0:
			tags.materials.append(material)
			slot = tags.materials.size() - 1
		material_slot[index] = slot
	for index: int in part_map:
		var part: VoxelPart = part_map[index]
		var slot := tags.parts.find(part)
		if slot < 0:
			tags.parts.append(part)
			tags.part_original.append(0)
			slot = tags.parts.size() - 1
		part_slot[index] = slot

	var source_cells := source.build_grid().cells
	var mats := PackedByteArray()
	mats.resize(source_cells.size())
	var parts_bytes := PackedByteArray()
	parts_bytes.resize(source_cells.size())
	for i in source_cells.size():
		var c := source_cells[i]
		if c == 0:
			continue
		mats[i] = material_slot.get(c, 0)
		var p: int = part_slot.get(c, 0)
		parts_bytes[i] = p
		if p != 0:
			tags.part_original[p] += 1
	grid.materials = mats
	grid.parts = parts_bytes
	return tags
