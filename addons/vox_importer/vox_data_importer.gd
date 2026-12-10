@tool
extends EditorImportPlugin

const VoxData := preload("voxel_model_data.gd")

func _get_importer_name() -> String:
	return "combustion.vox_data"

func _get_visible_name() -> String:
	return "Voxel Data"

func _get_recognized_extensions() -> PackedStringArray:
	return PackedStringArray(["vox"])

func _get_save_extension() -> String:
	return "res"

func _get_resource_type() -> String:
	return "Resource"

func _get_preset_count() -> int:
	return 1

func _get_preset_name(_preset_index: int) -> String:
	return "Default"

func _get_import_options(_path: String, _preset_index: int) -> Array[Dictionary]:
	return []

func _get_option_visibility(_path: String, _option_name: StringName, _options: Dictionary) -> bool:
	return true

func _get_priority() -> float:
	return 0.5

func _get_import_order() -> int:
	return 0

func _import(source_file: String, save_path: String, _options: Dictionary, _platform_variants: Array[String], _gen_files: Array[String]) -> Error:
	var f := FileAccess.open(source_file, FileAccess.READ)

	if f == null:
		return FileAccess.get_open_error()

	if f.get_buffer(4).get_string_from_ascii() != "VOX ":
		return ERR_FILE_UNRECOGNIZED

	f.get_32()

	if f.get_buffer(4).get_string_from_ascii() != "MAIN":
		return ERR_FILE_CORRUPT

	var main_content := f.get_32()
	var main_children := f.get_32()
	f.seek(f.get_position() + main_content)
	var end := f.get_position() + main_children
	var vox_size := Vector3i.ZERO
	var xyzi := PackedByteArray()
	var have_size := false
	var have_model := false
	var palette := PackedColorArray()
	var emission := PackedFloat32Array()

	emission.resize(256)

	while f.get_position() < end and not f.eof_reached():
		var id := f.get_buffer(4).get_string_from_ascii()
		var content_size := f.get_32()
		var children_size := f.get_32()
		var chunk_end := f.get_position() + content_size + children_size

		match id:
			"SIZE":
				if not have_size:
					var sx := f.get_32()
					var sy := f.get_32()
					var sz := f.get_32()

					vox_size = Vector3i(sx, sy, sz)
					have_size = true
			"XYZI":
				if not have_model:
					var count := f.get_32()

					xyzi = f.get_buffer(count * 4)
					have_model = true
			"RGBA":
				palette.resize(256)
				palette[0] = Color(0, 0, 0, 0)
				for i in 255:
					var r := f.get_8()
					var g := f.get_8()
					var b := f.get_8()
					var a := f.get_8()

					palette[i + 1] = Color8(r, g, b, a)
			"MATL":
				var mat_id := f.get_32()
				var props := _read_dict(f)

				if mat_id > 0 and mat_id < 256 and props.get("_type", "") == "_emit":
					emission[mat_id] = float(props.get("_emit", "1.0"))

		f.seek(chunk_end)

	if not have_model:
		push_error("No voxel model found in %s" % source_file)
		return ERR_FILE_CORRUPT

	if palette.is_empty():
		push_warning("%s has no palette chunk; using grey." % source_file)
		palette.resize(256)
		palette.fill(Color(0.6, 0.6, 0.6))

	var converted := PackedByteArray()
	converted.resize(xyzi.size())

	for i in range(0, xyzi.size(), 4):
		converted[i] = xyzi[i]
		converted[i + 1] = xyzi[i + 2]
		converted[i + 2] = vox_size.y - 1 - xyzi[i + 1]
		converted[i + 3] = xyzi[i + 3]

	var data := VoxData.new()

	data.size = Vector3i(vox_size.x, vox_size.z, vox_size.y)
	data.voxels = converted
	data.palette = palette
	data.palette_emission = emission
	data.static_mesh = VoxelGreedyMesher.build_mesh(data, 1.0, false)

	return ResourceSaver.save(data, "%s.%s" % [save_path, _get_save_extension()])

static func _read_string(f: FileAccess) -> String:
	var length := f.get_32()

	return f.get_buffer(length).get_string_from_utf8()

static func _read_dict(f: FileAccess) -> Dictionary:
	var result := {}
	var pairs := f.get_32()

	for i in pairs:
		var key := _read_string(f)

		result[key] = _read_string(f)

	return result
