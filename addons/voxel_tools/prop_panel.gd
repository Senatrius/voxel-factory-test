@tool
extends HSplitContainer
## The Voxel Prop panel: shows the preset being edited (worn, as painted, by material, by part),
## says what any voxel is, makes a region of the model a part, and places what the preset's
## features put on the model (hinges, devices) by clicking.

enum View { WORN, PAINTED, MATERIALS, PARTS }
enum Pick { NONE, PLACE, REGION }

const NOTHING := Color(0.42, 0.43, 0.45)

var undo: EditorUndoRedoManager

var _preset: VoxelBodyPreset
var _grid: VoxelGrid
var _placements: Array[Dictionary] = []
var _pick := Pick.NONE
var _region: Array[Vector3i] = []
var _yaw := 0.6
var _pitch := 0.35
var _distance := 3.0
var _target := Vector3.ZERO
var _updating := false

var _viewport := SubViewport.new()
var _camera := Camera3D.new()
var _root := Node3D.new()
var _body := MeshInstance3D.new()
var _door_pivot := Node3D.new()
var _door := MeshInstance3D.new()
var _attached := Node3D.new()
var _marks := MeshInstance3D.new()
var _marks_mesh := ImmediateMesh.new()
var _surface: SubViewportContainer

var _view := OptionButton.new()
var _variant := SpinBox.new()
var _legend := RichTextLabel.new()
var _info := Label.new()
var _region_button := Button.new()
var _region_label := Label.new()
var _part_box := HBoxContainer.new()
var _part_picker: Control
var _part: VoxelPart
var _make_part := Button.new()
var _placement := OptionButton.new()
var _place_button := Button.new()
var _coords: Array[SpinBox] = []
var _swing := HSlider.new()
var _swing_label := Label.new()
var _status := Label.new()


func _ready() -> void:
	custom_minimum_size = Vector2(0, 340)
	split_offset = -340
	_build_view()
	_build_side()
	_refresh()


## Shows a preset (null: nothing).
func edit(preset: VoxelBodyPreset) -> void:
	if _preset != null and _preset.changed.is_connected(_refresh):
		_preset.changed.disconnect(_refresh)
	var other := preset != _preset
	_preset = preset
	_region.clear()
	_set_pick(Pick.NONE)
	if _preset != null:
		_preset.changed.connect(_refresh)
	if is_node_ready():
		_refresh()
		if other:
			_info.text = "Click a voxel to see what it is." if preset != null else _info.text
			_update_region_label()
			_frame_view()


#region Actions

## Makes the picked region part `part`: slots of its own in the model file, and the preset told
## which. Returns what went wrong, or "".
func make_part(part: VoxelPart) -> String:
	var source := _preset.source as VoxelModelSource if _preset != null else null
	if source == null or source.model == null:
		return "Only single models can be repainted here."
	if part == null:
		return "Pick or make a part first."
	if _region.size() < 2:
		return "Pick the region's two corners first."
	var path := source.model.resource_path
	if not path.ends_with(".vox"):
		return "The model isn't a .vox file."
	var own: Array = []
	for slot: int in source.parts:
		if source.parts[slot] == part:
			own.append(slot)
	var problem: Array[String] = []
	var slots := VoxelRepaint.plan(source.model, _region[0], _region[1], own, problem)
	if slots.is_empty():
		return problem[0]
	var parts := source.parts.duplicate()
	for slot: int in slots:
		var target: int = slots[slot]
		if parts.has(target) and parts[target] != part:
			return "Slot %d in the region is already part \"%s\"." % [target, parts[target].display_name]
		parts[target] = part
	var before := FileAccess.get_file_as_bytes(path)
	var after := VoxelRepaint.apply(before, source.model.size, _region[0], _region[1], slots)
	if undo != null:
		undo.create_action("Make region a part", UndoRedo.MERGE_DISABLE, _preset)
		undo.add_do_method(self, &"_write_model", path, after)
		undo.add_undo_method(self, &"_write_model", path, before)
		undo.add_do_property(source, &"parts", parts)
		undo.add_undo_property(source, &"parts", source.parts)
		undo.add_do_method(self, &"_after_repaint")
		undo.add_undo_method(self, &"_after_repaint")
		undo.commit_action()
	else:
		_write_model(path, after)
		source.parts = parts
		_after_repaint()
	return ""


## Moves placement `index` to a point of the model (voxels).
func place(index: int, at: Vector3) -> void:
	var item: Dictionary = _placements[index]
	var feature: Resource = item.feature
	var property: StringName = item.property
	if feature.get(property) == at:
		return
	if undo != null:
		undo.create_action("Move %s" % item.title, UndoRedo.MERGE_ENDS, _preset)
		undo.add_do_property(feature, property, at)
		undo.add_undo_property(feature, property, feature.get(property))
		undo.add_do_method(self, &"_refresh")
		undo.add_undo_method(self, &"_refresh")
		undo.commit_action()
	else:
		feature.set(property, at)
		_refresh()


func _write_model(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_status.text = "Could not write %s." % path
		return
	file.store_buffer(bytes)
	file.close()
	if Engine.is_editor_hint():
		EditorInterface.get_resource_filesystem().reimport_files(PackedStringArray([path]))


func _after_repaint() -> void:
	VoxelPreview.clear()
	_refresh()

#endregion

#region What is shown

func _refresh() -> void:
	if not is_node_ready():
		return
	var ready_to_show := _preset != null and _preset.source != null
	for child in _attached.get_children():
		child.queue_free()
	_placements.clear()
	_grid = null
	_body.mesh = null
	_door.mesh = null
	if not ready_to_show:
		_info.text = "Select a prop preset (a .tres in data/props) to see it here."
		_marks_mesh.clear_surfaces()
		return
	_grid = _preset.source.build_grid()
	_root.scale = Vector3.ONE * _preset.voxel_size
	_variant.max_value = _preset.get_variant_count() - 1
	_variant.editable = _view.selected == View.WORN
	var features: Variant = _preset.get("features")
	if features is Array:
		for feature: Resource in features:
			if feature != null and feature.has_method(&"get_placements"):
				for item: Dictionary in feature.call(&"get_placements"):
					item["feature"] = feature
					_placements.append(item)
	_fill_placements()
	_draw_model()
	_attach_scenes()
	_draw_marks()
	_describe_foreign()


func _draw_model() -> void:
	var cells := _grid
	var palette := _preset.source.get_palette()
	_legend.text = ""
	match _view.selected:
		View.WORN:
			var worn := VoxelPreview.get_worn(_preset, int(_variant.value))
			if worn != null:
				cells = worn.grid
				palette = worn.palette
			elif _preset.weathering != null:
				_legend.text = "Not baked since it last changed: shown as painted. Bake it to see the wear."
		View.MATERIALS:
			var map := _preset.source.get_material_map()
			palette = _colors_by(func(slot: int) -> String:
				var material: VoxelMaterial = map.get(slot)
				return material.display_name if material != null else "Steel (default)")
		View.PARTS:
			var map := _preset.source.get_part_map()
			palette = _colors_by(func(slot: int) -> String:
				var part: VoxelPart = map.get(slot)
				return part.display_name if part != null else "")
	# The door of the chosen hinge is drawn on its own, so it can swing.
	var item := _get_placement()
	var door_slots := _door_slots(item)
	if door_slots.is_empty():
		_body.mesh = VoxelPreview.build(cells, palette)
		_swing.editable = false
		_swing_label.text = ""
		return
	var rest := VoxelGrid.new(cells.size)
	var door := VoxelGrid.new(cells.size)
	for i in _grid.cells.size():
		if _grid.cells[i] != VoxelGrid.EMPTY:
			(door if door_slots.has(int(_grid.cells[i])) else rest).cells[i] = cells.cells[i]
	_body.mesh = VoxelPreview.build(rest, palette)
	_door.mesh = VoxelPreview.build(door, palette)
	_swing.editable = true
	_swing.max_value = item.degrees
	var hinge: Vector3 = item.feature.get(item.property)
	var axis: Vector3 = (item.axis as Vector3).normalized()
	var found := VoxelSwing.check(_grid, door_slots, hinge, axis, item.degrees)
	if found.angle < 0.0:
		_swing_label.text = "Swings clear to %d°." % item.degrees
	else:
		_swing_label.text = "Cuts into the rest from %d° (up to %d voxels)." % [found.angle, found.voxels]
	_turn_door()


func _turn_door() -> void:
	var item := _get_placement()
	if item.is_empty() or not item.has("axis"):
		return
	var hinge: Vector3 = item.feature.get(item.property)
	var turn := Basis((item.axis as Vector3).normalized(), deg_to_rad(_swing.value))
	_door_pivot.transform = Transform3D(turn, hinge)
	_door.position = -hinge


## One colour per name; names go in the legend. "" is grey and not listed.
func _colors_by(name_of: Callable) -> PackedColorArray:
	var out := PackedColorArray()
	out.resize(256)
	var known := {}
	var counts := PackedInt32Array()
	counts.resize(256)
	for cell in _grid.cells:
		counts[cell] += 1
	for slot in range(1, 256):
		if counts[slot] == 0:
			continue
		var title: String = name_of.call(slot)
		if title == "":
			out[slot] = NOTHING
			continue
		if not known.has(title):
			known[title] = Color.from_hsv(fmod(known.size() * 0.61803, 1.0), 0.6, 0.95)
			_legend.text += "[color=#%s]■[/color] %s\n" % [known[title].to_html(false), title]
		out[slot] = known[title]
	if known.is_empty():
		_legend.text = "None."
	return out


func _attach_scenes() -> void:
	for item in _placements:
		var scene: PackedScene = item.get("scene")
		if scene == null:
			continue
		var node := scene.instantiate() as Node3D
		if node == null:
			continue
		node.process_mode = Node.PROCESS_MODE_DISABLED
		var at: Vector3 = item.feature.get(item.property)
		# Scenes are in meters, the preview's root in voxels.
		node.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(item.yaw_degrees)).scaled(
				Vector3.ONE / _preset.voxel_size), at)
		_attached.add_child(node)


func _draw_marks() -> void:
	_marks_mesh.clear_surfaces()
	if _grid == null:
		return
	_marks_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	# Always something, or ending the surface fails: the model's front bottom edge.
	_line(Vector3(0, 0, _grid.size.z), Vector3(_grid.size.x, 0, _grid.size.z), Color(0.5, 0.5, 0.5))
	if not _region.is_empty():
		var a := _region[0]
		var b: Vector3i = _region[1] if _region.size() > 1 else a
		_box(Vector3(a.min(b)), Vector3(a.max(b)) + Vector3.ONE, Color(0.3, 1.0, 0.5))
	var item := _get_placement()
	if not item.is_empty():
		var at: Vector3 = item.feature.get(item.property)
		for axis in 3:
			var arm := Vector3.ZERO
			arm[axis] = 3.0
			_line(at - arm, at + arm, Color(1.0, 0.75, 0.1))
		if item.has("axis"):
			var along: Vector3 = (item.axis as Vector3).normalized().abs() * Vector3(_grid.size)
			var start := at * (Vector3.ONE - (item.axis as Vector3).normalized().abs())
			_line(start, start + along, Color(1.0, 0.75, 0.1))
	_marks_mesh.surface_end()


func _line(a: Vector3, b: Vector3, color: Color) -> void:
	_marks_mesh.surface_set_color(color)
	_marks_mesh.surface_add_vertex(a)
	_marks_mesh.surface_set_color(color)
	_marks_mesh.surface_add_vertex(b)


func _box(lo: Vector3, hi: Vector3, color: Color) -> void:
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		for corner in 4:
			var a := lo
			a[u] = hi[u] if corner & 1 else lo[u]
			a[v] = hi[v] if corner & 2 else lo[v]
			var b := a
			b[axis] = hi[axis]
			_line(a, b, color)


func _describe_foreign() -> void:
	_status.text = ""
	var palette := VoxelPalette.get_project()
	var source := _preset.source as VoxelModelSource
	if palette == null or source == null or source.model == null:
		return
	var foreign := palette.get_foreign_slots(source.model)
	if not foreign.is_empty():
		_status.text = "Painted with another palette (slots %s): Project > Tools > Convert Models To Project Palette." \
				% ", ".join(Array(foreign).map(str))

#endregion

#region Picking

func _on_view_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		if motion.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			if motion.shift_pressed:
				var pan := _distance * 0.0015
				_target += (-_camera.global_basis.x * motion.relative.x + _camera.global_basis.y * motion.relative.y) * pan
			else:
				_yaw -= motion.relative.x * 0.01
				_pitch = clampf(_pitch + motion.relative.y * 0.01, -1.5, 1.5)
			_update_camera()
		return
	var button := event as InputEventMouseButton
	if button == null or not button.pressed:
		return
	match button.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			_distance *= 0.9
			_update_camera()
		MOUSE_BUTTON_WHEEL_DOWN:
			_distance *= 1.1
			_update_camera()
		MOUSE_BUTTON_LEFT:
			click(button.position)


## A left click at a point of the view.
func click(at: Vector2) -> void:
	if _grid == null:
		return
	var from := _camera.project_ray_origin(at) / _preset.voxel_size
	var to := from + _camera.project_ray_normal(at) * 100.0 / _preset.voxel_size
	var hit := VoxelRaycast.trace_grid(_grid, from, to)
	if hit.is_empty():
		_info.text = ""
		return
	var cell: Vector3i = hit.cell
	_info.text = describe(cell)
	match _pick:
		Pick.PLACE:
			# On the clicked face, at the nearest corner or middle of an edge of the voxel.
			var point := from.lerp(to, hit.t)
			_set_pick(Pick.NONE)
			place(_placement.selected, (point * 2.0).round() * 0.5)
		Pick.REGION:
			if _region.size() >= 2:
				_region.clear()
			_region.append(cell)
			if _region.size() == 2:
				_set_pick(Pick.NONE)
			_update_region_label()
			_draw_marks()


## What a voxel is, in words.
func describe(cell: Vector3i) -> String:
	var slot := _grid.get_cell(cell)
	var palette := VoxelPalette.get_project()
	var material: VoxelMaterial = _preset.source.get_material_map().get(slot)
	var part: VoxelPart = _preset.source.get_part_map().get(slot)
	var text := "Voxel (%d, %d, %d)\nSlot %d: %s\nMaterial: %s\nPart: %s" % [cell.x, cell.y, cell.z, slot,
			palette.get_slot_name(slot) if palette != null else "?",
			material.display_name if material != null else "Steel (default)",
			part.display_name if part != null else "none"]
	var group := palette.get_group(slot) if palette != null else null
	if group != null:
		text += "\nGroup: %s" % group.title
	return text


func _set_pick(value: Pick) -> void:
	_pick = value
	_place_button.set_pressed_no_signal(value == Pick.PLACE)
	_region_button.set_pressed_no_signal(value == Pick.REGION)


func _update_region_label() -> void:
	match _region.size():
		0:
			_region_label.text = "Pick two opposite corners."
		1:
			_region_label.text = "From %s: pick the other corner." % _region[0]
		_:
			_region_label.text = "%s to %s" % [_region[0], _region[1]]

#endregion

#region Placements

func _get_placement() -> Dictionary:
	var index := _placement.selected
	return _placements[index] if index >= 0 and index < _placements.size() else {}


func _door_slots(item: Dictionary) -> Array:
	var out := []
	if item.is_empty() or item.get("part") == null:
		return out
	var parts := _preset.source.get_part_map()
	for slot: int in parts:
		if parts[slot] == item.part:
			out.append(slot)
	return out


func _fill_placements() -> void:
	_updating = true
	var selected := maxi(_placement.selected, 0)
	_placement.clear()
	for item in _placements:
		_placement.add_item(item.title)
	if not _placements.is_empty():
		_placement.select(mini(selected, _placements.size() - 1))
	var item := _get_placement()
	_place_button.disabled = item.is_empty()
	var at: Vector3 = item.feature.get(item.property) if not item.is_empty() else Vector3.ZERO
	for axis in 3:
		_coords[axis].editable = not item.is_empty()
		_coords[axis].value = at[axis]
	_updating = false


func _on_coords_changed(_value: float) -> void:
	if not _updating and not _get_placement().is_empty():
		place(_placement.selected, Vector3(_coords[0].value, _coords[1].value, _coords[2].value))

#endregion

#region Layout

func _build_view() -> void:
	_surface = SubViewportContainer.new()
	_surface.stretch = true
	_surface.size_flags_horizontal = SIZE_EXPAND_FILL
	_surface.custom_minimum_size = Vector2(300, 200)
	_surface.gui_input.connect(_on_view_input)
	_surface.tooltip_text = "Click: what is this voxel. Right drag: turn. Shift + right drag: move. Wheel: zoom."
	add_child(_surface)
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_surface.add_child(_viewport)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.16, 0.17, 0.19)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.75, 0.8, 0.9)
	environment.environment.ambient_light_energy = 0.7
	environment.environment.glow_enabled = true
	_viewport.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 35, 0)
	sun.shadow_enabled = true
	_viewport.add_child(sun)
	_viewport.add_child(_camera)
	_viewport.add_child(_root)
	_root.add_child(_body)
	_root.add_child(_door_pivot)
	_door_pivot.add_child(_door)
	_root.add_child(_attached)
	_marks.mesh = _marks_mesh
	var lines := StandardMaterial3D.new()
	lines.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lines.vertex_color_use_as_albedo = true
	lines.no_depth_test = true
	_marks.material_override = lines
	_root.add_child(_marks)


func _build_side() -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(320, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(column)

	var row := _row(column, "Show")
	for title: String in ["Worn", "As painted", "Materials", "Parts"]:
		_view.add_item(title)
	_view.size_flags_horizontal = SIZE_EXPAND_FILL
	_view.item_selected.connect(func(_index: int) -> void: _refresh())
	row.add_child(_view)
	_variant.tooltip_text = "Which worn variant"
	_variant.value_changed.connect(func(_value: float) -> void: if _view.selected == View.WORN: _refresh())
	row.add_child(_variant)
	_legend.bbcode_enabled = true
	_legend.fit_content = true
	column.add_child(_legend)
	_info.text = "Click a voxel to see what it is."
	column.add_child(_info)

	_title(column, "Make a part")
	row = _row(column, "Region")
	_region_button.text = "Pick corners"
	_region_button.toggle_mode = true
	_region_button.toggled.connect(func(on: bool) -> void: _set_pick(Pick.REGION if on else Pick.NONE))
	row.add_child(_region_button)
	_region_label.size_flags_horizontal = SIZE_EXPAND_FILL
	_region_label.clip_text = true
	row.add_child(_region_label)
	_update_region_label()
	_part_box = _row(column, "Part")
	if Engine.is_editor_hint():
		var picker := EditorResourcePicker.new()
		picker.base_type = "VoxelPart"
		picker.size_flags_horizontal = SIZE_EXPAND_FILL
		picker.resource_changed.connect(func(part: Resource) -> void: _part = part as VoxelPart)
		_part_box.add_child(picker)
		_part_picker = picker
	_make_part.text = "Make the region this part"
	_make_part.tooltip_text = "Repaints the region in slots of its own (the same colours' twins) in the .vox file, and lists them as this part on the preset."
	_make_part.pressed.connect(func() -> void:
		var problem := make_part(_part)
		_status.text = problem if problem != "" else "Done. Save the preset (Ctrl+S) to keep it.")
	column.add_child(_make_part)

	_title(column, "Place on the model")
	_placement.item_selected.connect(func(_index: int) -> void:
		_swing.set_value_no_signal(0.0)
		_refresh())
	column.add_child(_placement)
	row = _row(column, "At")
	for axis in 3:
		var box := SpinBox.new()
		box.min_value = -512
		box.max_value = 512
		box.step = 0.1
		box.prefix = "xyz"[axis]
		box.size_flags_horizontal = SIZE_EXPAND_FILL
		box.value_changed.connect(_on_coords_changed)
		row.add_child(box)
		_coords.append(box)
	_place_button.text = "Click where it goes"
	_place_button.toggle_mode = true
	_place_button.toggled.connect(func(on: bool) -> void: _set_pick(Pick.PLACE if on else Pick.NONE))
	column.add_child(_place_button)
	row = _row(column, "Open")
	_swing.size_flags_horizontal = SIZE_EXPAND_FILL
	_swing.size_flags_vertical = SIZE_SHRINK_CENTER
	_swing.value_changed.connect(func(_value: float) -> void: _turn_door())
	row.add_child(_swing)
	column.add_child(_swing_label)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.modulate = Color(1.0, 0.8, 0.4)
	column.add_child(_status)


func _title(column: Control, text: String) -> void:
	column.add_child(HSeparator.new())
	var label := Label.new()
	label.text = text
	column.add_child(label)


func _row(column: Control, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 56
	row.add_child(label)
	column.add_child(row)
	return row


func _frame_view() -> void:
	if _grid == null:
		return
	var size := Vector3(_grid.size) * _preset.voxel_size
	_target = size * 0.5
	_distance = size.length() * 0.95
	_update_camera()


func _update_camera() -> void:
	var offset := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch)) * _distance
	_camera.near = 0.01
	_camera.position = _target + offset
	_camera.look_at(_target)

#endregion
