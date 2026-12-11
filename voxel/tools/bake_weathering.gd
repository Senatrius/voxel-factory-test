extends Node
## Bakes every preset's weathering from the command line:
##   godot --headless --path . res://voxel/tools/bake_weathering.tscn


func _ready() -> void:
	var start := Time.get_ticks_msec()
	var count := VoxelBodyPreset.bake_all()
	print("Baked weathering for %d presets in %.1f s." % [count, (Time.get_ticks_msec() - start) / 1000.0])
	get_tree().quit()
