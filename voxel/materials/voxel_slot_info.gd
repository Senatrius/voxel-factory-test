@tool
class_name VoxelSlotInfo
extends RefCounted
## What VoxelWeathering needs to know about each palette slot of one source: how it ages, whether
## it is left alone, and which slots belong to the same surface (no seam between them).

## Per slot; null ages as painted steel.
var wears: Array[VoxelWear] = []
## 1: weathering leaves the slot alone.
var clean := PackedByteArray()
## Slots with the same number are one surface: rust starts in seams between different ones.
var surface := PackedInt32Array()
## Light per slot (0: none).
var glow := PackedFloat32Array()


func _init() -> void:
	wears.resize(256)
	clean.resize(256)
	surface.resize(256)
	glow.resize(256)
	for slot in 256:
		surface[slot] = slot


## palette may be null (slots mean nothing by themselves). materials and parts: the source's own
## maps, slot -> resource; its materials win over the palette's.
static func build(palette: VoxelPalette, materials: Dictionary, parts: Dictionary,
		protected_slots: PackedInt32Array) -> VoxelSlotInfo:
	var info := VoxelSlotInfo.new()
	var part_list: Array = []
	for slot in range(1, 256):
		var group := palette.get_group(slot) if palette != null else null
		if group != null:
			info.wears[slot] = group.get_wear()
			info.clean[slot] = 1 if group.clean else 0
			info.glow[slot] = group.glow
			info.surface[slot] = 1000 + palette.groups.find(group)
		if materials.has(slot):
			var material := materials[slot] as VoxelMaterial
			info.wears[slot] = material.wear if material != null else null
		var part: VoxelPart = parts.get(slot)
		if part != null:
			if not part_list.has(part):
				part_list.append(part)
			info.surface[slot] += 10000 * (part_list.find(part) + 1)
	for slot in protected_slots:
		info.clean[slot] = 1
	return info


## Everything that changes how `slots` weather, as text, for the bake's fingerprint.
func describe(slots: PackedInt32Array) -> String:
	var out := ""
	for slot in slots:
		var w := wears[slot]
		out += "%d:%d:%d:%s" % [slot, clean[slot], surface[slot], glow[slot]]
		if w != null:
			out += ":%s:%s:%s:%s:%s:%s" % [w.painted, w.rust, w.patina, w.patina_color.to_html(), w.stain, w.grime]
		out += "|"
	return out
