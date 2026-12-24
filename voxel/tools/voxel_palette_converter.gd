@tool
class_name VoxelPaletteConverter
extends RefCounted
## Moves .vox models painted with another palette onto the project's VoxelPalette, and updates the
## presets that use them (materials, parts, protected slots). Slots that already match stay.
##
## Each foreign slot goes to the palette slot nearest in colour among those of the material the
## preset says it is (any material if no preset uses the model yet). Two parts never end up in
## one slot, nor a part in a slot its surroundings use: the second takes the twin (slot + 128).
##
## Runs in the editor (Project > Tools > Convert Models To Project Palette): saved from a running
## game, resources would lose their UIDs.

## A model file with a hand-picked slot where the nearest colour isn't what is meant:
## { "res://...vox": { old slot: new slot } }.
var picks := {}
## What was done, one line per model.
var report := PackedStringArray()
var changed_files := PackedStringArray()

var _palette := VoxelPalette.get_project()


## Converts every model under `folder` that isn't on the project palette. Returns how many.
func convert_all(folder := "res://") -> int:
	if _palette == null:
		push_error("No project palette: set %s." % VoxelPalette.SETTING)
		return 0
	var sources := _find_sources("res://")
	var count := 0
	for path in _files(folder, "vox"):
		if _convert(path, sources.get(path, [])):
			count += 1
	return count


## The models under `folder` with slots that aren't the project palette's, as readable lines.
static func check(folder := "res://") -> PackedStringArray:
	var out := PackedStringArray()
	var palette := VoxelPalette.get_project()
	if palette == null:
		return out
	for path in _files(folder, "vox"):
		var model := load(path) as VoxelModelData
		if model == null:
			continue
		var foreign := palette.get_foreign_slots(model)
		if not foreign.is_empty():
			out.append("%s: slots %s" % [path, foreign])
	return out


## Writes the palette as the 256 x 1 image MagicaVoxel loads (pixel 0 is slot 1).
static func write_image(palette: VoxelPalette, path: String) -> Error:
	var image := Image.create_empty(256, 1, false, Image.FORMAT_RGBA8)
	image.fill(Color.BLACK)
	for slot in range(1, mini(palette.colors.size(), 256)):
		var c := palette.colors[slot]
		image.set_pixel(slot - 1, 0, Color(c.r, c.g, c.b))
	return image.save_png(path)


func _convert(path: String, users: Array) -> bool:
	var model := load(path) as VoxelModelData
	if model == null:
		return false
	var forced: Dictionary = picks.get(path, {})
	if _palette.get_foreign_slots(model).is_empty() and forced.is_empty():
		return false
	var counts := PackedInt32Array()
	counts.resize(256)
	for i in model.get_voxel_count():
		counts[model.get_palette_index(i)] += 1
	var used: Array = Array(model.get_used_slots())
	# The surroundings first, then parts, big surfaces before small: they get the plain slots.
	used.sort_custom(func(a: int, b: int) -> bool:
		var part_a := _part_key(a, users) != ""
		var part_b := _part_key(b, users) != ""
		return counts[a] > counts[b] if part_a == part_b else part_b)
	var target := {}
	var owner := {}
	# Slots already right (or picked) claim theirs before anything is matched by colour.
	for slot: int in used:
		if forced.has(slot):
			target[slot] = forced[slot]
		elif _palette.matches(slot, model.palette[slot]):
			target[slot] = slot
		if target.has(slot):
			owner[target[slot]] = _part_key(slot, users)
	for slot: int in used:
		if target.has(slot):
			continue
		var key := _part_key(slot, users)
		target[slot] = _pick(model.palette[slot], _material(slot, users), not users.is_empty(), key, owner)
		owner[target[slot]] = key
	if not _rewrite(path, target):
		return false
	changed_files.append(path)
	var line := path.get_file() + ":"
	for slot: int in used:
		line += " %d>%d" % [slot, target[slot]]
	report.append(line)
	for user: Dictionary in users:
		_update_source(user.source, model, target, user.path)
	return true


## The nearest free slot: colour distance among the slots of the right material.
func _pick(color: Color, material: VoxelMaterial, know_material: bool, key: String, owner: Dictionary) -> int:
	var best := 1
	var best_distance := INF
	for slot in range(1, 256):
		var group := _palette.get_group(slot)
		if group == null or group.glow > 0.0 or (know_material and group.material != material):
			continue
		if owner.has(slot) and owner[slot] != key:
			continue
		# A twin only when its original is taken.
		var original := slot - VoxelPalette.TWIN_OFFSET
		if original > 0 and (not owner.has(original) or owner[original] == key):
			continue
		var c := _palette.get_color(slot)
		var d := Vector3(c.r - color.r, c.g - color.g, c.b - color.b).length_squared()
		if d < best_distance:
			best_distance = d
			best = slot
	return best


func _update_source(source: VoxelSource, model: VoxelModelData, target: Dictionary, file: String) -> void:
	var materials: Dictionary[int, VoxelMaterial] = {}
	var parts: Dictionary[int, VoxelPart] = {}
	var clean := PackedInt32Array()
	var old_materials: Dictionary = source.get("materials")
	var old_parts: Dictionary = source.get_part_map()
	var modules := source is VoxelAssemblySource
	for slot: int in old_parts:
		# Modules of one assembly may paint different things: keep what other models use.
		if target.has(slot):
			parts[target[slot]] = old_parts[slot]
		elif modules:
			parts[slot] = old_parts[slot]
	for slot: int in old_materials:
		if not target.has(slot):
			continue
		var group := _palette.get_group(target[slot])
		if group == null or group.material != old_materials[slot]:
			if not picks.get(model.resource_path, {}).has(slot):
				materials[target[slot]] = old_materials[slot]
	for slot in PackedInt32Array(source.get("protected_indices")):
		if target.has(slot):
			var group := _palette.get_group(target[slot])
			if (group == null or not group.clean) and not clean.has(target[slot]):
				clean.append(target[slot])
	source.set("materials", materials)
	source.set("part_map" if modules else "parts", parts)
	source.set("protected_indices", clean)
	var holder := load(file)
	if ResourceSaver.save(holder, file) != OK:
		push_error("Could not save %s." % file)
	elif not changed_files.has(file):
		changed_files.append(file)


## The parts a slot belongs to over all users, as a comparable key ("" for none).
static func _part_key(slot: int, users: Array) -> String:
	var key := ""
	for user: Dictionary in users:
		var part: VoxelPart = user.source.get_part_map().get(slot)
		if part != null:
			key += str(part.get_instance_id()) + ";"
	return key


static func _material(slot: int, users: Array) -> VoxelMaterial:
	for user: Dictionary in users:
		var own: Dictionary = user.source.get("materials")
		if own.has(slot):
			return own[slot]
	return null


## Every model source in the project's resource files: { vox path: [{ path, source }] }.
static func _find_sources(folder: String) -> Dictionary:
	var out := {}
	for file in _files(folder, "tres"):
		var res := load(file)
		if res == null or not "source" in res:
			continue
		var models: Array[VoxelModelData] = []
		var source := res.get("source") as VoxelSource
		if source is VoxelModelSource:
			models.append((source as VoxelModelSource).model)
		elif source is VoxelAssemblySource:
			for part in (source as VoxelAssemblySource).parts:
				if part != null and not models.has(part.model):
					models.append(part.model)
		for model in models:
			if model == null or not model.resource_path.ends_with(".vox"):
				continue
			if not out.has(model.resource_path):
				out[model.resource_path] = []
			out[model.resource_path].append({"path": file, "source": source})
	return out


## Rewrites the file's voxels to their new slots and gives it the project palette, leaving the
## rest (layers, scene graph, cameras) as MagicaVoxel wrote it.
func _rewrite(path: String, target: Dictionary) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 20 or bytes.slice(0, 4).get_string_from_ascii() != "VOX ":
		return false
	var out := bytes.slice(0, 20)
	var at := 20
	var has_palette := false
	while at + 12 <= bytes.size():
		var id := bytes.slice(at, at + 4).get_string_from_ascii()
		var length := bytes.decode_u32(at + 4)
		var chunk := bytes.slice(at, at + 12 + length)
		at += 12 + length
		match id:
			"XYZI":
				for i in range(16 + 3, chunk.size(), 4):
					chunk[i] = target.get(chunk[i], chunk[i])
			"RGBA":
				chunk = _palette_chunk()
				has_palette = true
			"IMAP":
				# MagicaVoxel's own reordering of the old palette.
				continue
		out.append_array(chunk)
	if not has_palette:
		out.append_array(_palette_chunk())
	out.encode_u32(16, out.size() - 20)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Could not write %s." % path)
		return false
	file.store_buffer(out)
	return true


func _palette_chunk() -> PackedByteArray:
	var chunk := "RGBA".to_ascii_buffer()
	chunk.resize(12 + 1024)
	chunk.encode_u32(4, 1024)
	chunk.encode_u32(8, 0)
	for slot in range(1, 256):
		var c := _palette.get_color(slot)
		var o := 12 + (slot - 1) * 4
		chunk[o] = c.r8
		chunk[o + 1] = c.g8
		chunk[o + 2] = c.b8
		chunk[o + 3] = 255
	return chunk


static func _files(folder: String, extension: String) -> PackedStringArray:
	var out := PackedStringArray()
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() == extension and ResourceLoader.exists(folder.path_join(file)):
			out.append(folder.path_join(file))
	for dir in DirAccess.get_directories_at(folder):
		if not dir.begins_with(".") and dir != "baked" and dir != "native":
			out.append_array(_files(folder.path_join(dir), extension))
	return out
