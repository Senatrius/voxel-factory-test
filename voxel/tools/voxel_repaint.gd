@tool
class_name VoxelRepaint
extends RefCounted
## Gives a region of a .vox model slots of its own, so it can be a part (a door, a lid), without
## changing how it looks: every slot the region shares with the rest of the model becomes its
## twin (slot + 128), or another free slot of the same group.


## The new slot for each slot in the region (inclusive corners, in voxels of the model), or an
## empty dictionary if there is none left for one of them (see `problem`). own_slots: slots that
## are the part's already; they stay.
static func plan(model: VoxelModelData, from: Vector3i, to: Vector3i, own_slots: Array, problem: Array[String] = []) -> Dictionary:
	var lo := from.min(to)
	var hi := from.max(to)
	var inside := {}
	var outside := {}
	for i in model.get_voxel_count():
		var p := model.get_voxel_position(i)
		var within := p.x >= lo.x and p.y >= lo.y and p.z >= lo.z and p.x <= hi.x and p.y <= hi.y and p.z <= hi.z
		(inside if within else outside)[model.get_palette_index(i)] = true
	if inside.is_empty():
		problem.append("There are no voxels in the region.")
		return {}
	var palette := VoxelPalette.get_project()
	var out := {}
	for slot: int in inside:
		if own_slots.has(slot) or not outside.has(slot):
			out[slot] = slot
			continue
		var target := VoxelPalette.twin_of(slot)
		if target <= 0 or target > 255 or (_taken(target, inside, outside, out) and not own_slots.has(target)):
			target = _free_like(slot, palette, inside, outside, out)
		if target < 0:
			problem.append("No free slot left that looks like slot %d." % slot)
			return {}
		out[slot] = target
	return out


## The file's bytes with the region repainted by a plan(). size: the model's size in Godot's axes.
static func apply(bytes: PackedByteArray, size: Vector3i, from: Vector3i, to: Vector3i, slots: Dictionary) -> PackedByteArray:
	var lo := from.min(to)
	var hi := from.max(to)
	var out := bytes.duplicate()
	var at := 20
	while at + 12 <= out.size():
		var length := out.decode_u32(at + 4)
		if out.slice(at, at + 4).get_string_from_ascii() == "XYZI":
			for i in range(at + 16, at + 12 + length, 4):
				# MagicaVoxel is z up; the importer turns it (see VoxDataImporter).
				var p := Vector3i(out[i], out[i + 2], size.z - 1 - out[i + 1])
				if p.x >= lo.x and p.y >= lo.y and p.z >= lo.z and p.x <= hi.x and p.y <= hi.y and p.z <= hi.z:
					out[i + 3] = slots.get(out[i + 3], out[i + 3])
			break
		at += 12 + length
	return out


static func _taken(slot: int, inside: Dictionary, outside: Dictionary, planned: Dictionary) -> bool:
	return inside.has(slot) or outside.has(slot) or planned.values().has(slot)


static func _free_like(slot: int, palette: VoxelPalette, inside: Dictionary, outside: Dictionary, planned: Dictionary) -> int:
	if palette == null or palette.get_group(slot) == null:
		return -1
	var color := palette.get_color(slot)
	var best := -1
	var best_distance := INF
	for other in range(1, 256):
		if palette.get_group(other) != palette.get_group(slot) or _taken(other, inside, outside, planned):
			continue
		var c := palette.get_color(other)
		var d := Vector3(c.r - color.r, c.g - color.g, c.b - color.b).length_squared()
		if d < best_distance:
			best_distance = d
			best = other
	return best
