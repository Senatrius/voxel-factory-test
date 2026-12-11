@tool
extends EditorPlugin
## Adds Project > Tools > Bake Voxel Weathering: re-bakes every preset's weathered variants.
## Running the game from the editor also re-bakes any that are missing or out of date, so this
## is for baking everything before an export, or after changing a weathering style.

const MENU_BAKE := "Bake Voxel Weathering"


func _enter_tree() -> void:
	add_tool_menu_item(MENU_BAKE, _bake)


func _exit_tree() -> void:
	remove_tool_menu_item(MENU_BAKE)


func _bake() -> void:
	var start := Time.get_ticks_msec()
	var count := VoxelBodyPreset.bake_all()
	EditorInterface.get_resource_filesystem().scan()
	print("Baked weathering for %d presets in %.1f s." % [count, (Time.get_ticks_msec() - start) / 1000.0])
