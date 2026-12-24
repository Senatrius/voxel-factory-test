class_name VoxelTags
extends RefCounted
## The materials and parts of one spawned object, shared by every piece cut from it.
## Per-cell slots live in VoxelGrid.materials and VoxelGrid.parts and index these arrays.
## Slot 0 means "none": the body's default material, or not part of any part.

var materials: Array[VoxelMaterial] = [null]
var parts: Array[VoxelPart] = [null]
## Voxel count of each part when spawned, for integrity.
var part_original := PackedInt32Array([0])


## Reads the material and part maps of a source and fills grid.materials and grid.parts.
## `grid` must have the source's cell layout (weathering recolours cells but never moves them).
## Returns null, leaving the grid untagged, if the source defines neither map.
static func tag(grid: VoxelGrid, source: VoxelSource) -> VoxelTags:
	var material_map := source.get_material_map()
	var part_map := source.get_part_map()
	if material_map.is_empty() and part_map.is_empty():
		return null
	var tags := VoxelTags.new()
	var material_slot := _slots(material_map, tags.materials)
	var part_slot := _slots(part_map, tags.parts)
	tags.part_original.resize(tags.parts.size())

	var source_cells := source.build_grid().cells
	var mats := PackedByteArray()
	mats.resize(source_cells.size())
	var parts := PackedByteArray()
	parts.resize(source_cells.size())
	# Slot per palette index, and whole empty rows skipped: big machines are mostly air.
	var material_of := PackedByteArray()
	material_of.resize(256)
	for index in material_slot:
		material_of[index] = material_slot[index]
	var part_of := PackedByteArray()
	part_of.resize(256)
	for index in part_slot:
		part_of[index] = part_slot[index]
	var width := grid.size.x
	for row in range(0, source_cells.size(), width):
		if source_cells.slice(row, row + width).count(VoxelGrid.EMPTY) == width:
			continue
		for i in range(row, row + width):
			var c := source_cells[i]
			if c == VoxelGrid.EMPTY:
				continue
			mats[i] = material_of[c]
			var p := part_of[c]
			parts[i] = p
			if p != 0:
				tags.part_original[p] += 1
	grid.materials = mats
	grid.parts = parts
	return tags


## A new tags object for another spawn of the same source: the same (read-only) lists, but its
## own identity, so pieces of one spawn can be told from pieces of another.
func copy() -> VoxelTags:
	var other := VoxelTags.new()
	other.materials = materials
	other.parts = parts
	other.part_original = part_original
	return other


## Adds each distinct resource of `map` (palette index -> resource) to `list` and returns
## palette index -> slot in `list`.
static func _slots(map: Dictionary, list: Array) -> Dictionary[int, int]:
	var slot_of: Dictionary[int, int] = {}
	for index: int in map:
		var resource: Resource = map[index]
		var slot := list.find(resource)
		if slot < 0:
			list.append(resource)
			slot = list.size() - 1
		slot_of[index] = slot
	return slot_of
