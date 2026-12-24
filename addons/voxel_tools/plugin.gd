@tool
extends EditorPlugin
## Editor tools for the voxel engine:
## - the Voxel Prop panel (bottom), for the preset being edited: see it, make parts, place hinges
##   and devices;
## - Project > Tools: bake the weathering, convert models painted with another palette, write the
##   palette image MagicaVoxel loads.

const PropPanel := preload("prop_panel.gd")
const MENU_BAKE := "Bake Voxel Weathering"
const MENU_CONVERT := "Convert Models To Project Palette"
const MENU_IMAGE := "Write Palette Image For MagicaVoxel"
const PALETTE_IMAGE := "res://tools/palette/scrap_palette.png"

var _panel: PropPanel


func _enter_tree() -> void:
	add_tool_menu_item(MENU_BAKE, _bake)
	add_tool_menu_item(MENU_CONVERT, _convert)
	add_tool_menu_item(MENU_IMAGE, _write_image)
	_panel = PropPanel.new()
	_panel.undo = get_undo_redo()
	add_control_to_bottom_panel(_panel, "Voxel Prop")
	EditorInterface.get_resource_filesystem().resources_reimported.connect(_on_reimported)


func _exit_tree() -> void:
	remove_tool_menu_item(MENU_BAKE)
	remove_tool_menu_item(MENU_CONVERT)
	remove_tool_menu_item(MENU_IMAGE)
	EditorInterface.get_resource_filesystem().resources_reimported.disconnect(_on_reimported)
	remove_control_from_bottom_panel(_panel)
	_panel.queue_free()


func _handles(object: Object) -> bool:
	return object is VoxelBodyPreset


func _edit(object: Object) -> void:
	_panel.edit(object as VoxelBodyPreset)


func _make_visible(visible: bool) -> void:
	if visible:
		make_bottom_panel_item_visible(_panel)


func _on_reimported(paths: PackedStringArray) -> void:
	for path in paths:
		if path.ends_with(".vox"):
			_refresh_previews()
			return


## Redraws the panel and the spawners in the open scene from the files as they are now.
func _refresh_previews() -> void:
	VoxelPreview.clear()
	_panel._refresh()
	var root := EditorInterface.get_edited_scene_root()
	if root != null:
		for spawner: VoxelSpawner in root.find_children("*", "VoxelSpawner", true, false):
			spawner._refresh_preview()


func _bake() -> void:
	var start := Time.get_ticks_msec()
	var count := VoxelBodyPreset.bake_all()
	EditorInterface.get_resource_filesystem().scan()
	_refresh_previews()
	print("Baked weathering for %d presets in %.1f s." % [count, (Time.get_ticks_msec() - start) / 1000.0])


func _convert() -> void:
	var converter := VoxelPaletteConverter.new()
	var count := converter.convert_all()
	if count == 0:
		print("Every model is painted with the project palette already.")
		return
	for line in converter.report:
		print("  ", line)
	var models := PackedStringArray()
	for path in converter.changed_files:
		if path.ends_with(".vox"):
			models.append(path)
	EditorInterface.get_resource_filesystem().reimport_files(models)
	print("Converted %d models (old slot > new slot above). Bake the weathering next." % count)


func _write_image() -> void:
	var palette := VoxelPalette.get_project()
	if palette == null:
		push_error("No project palette: set %s in the project settings." % VoxelPalette.SETTING)
	elif VoxelPaletteConverter.write_image(palette, PALETTE_IMAGE) == OK:
		print("Wrote %s: load it in MagicaVoxel's palette panel." % PALETTE_IMAGE)
