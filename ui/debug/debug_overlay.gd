class_name DebugOverlay
extends CanvasLayer
## Developer overlay: frame time and the cost of the most recent voxel edit. Toggle with the
## debug action (F3).

@onready var _label: Label = $Stats


func _ready() -> void:
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(InputActions.DEBUG):
		visible = not visible


func _process(_delta: float) -> void:
	if not visible:
		return
	var edit_ms := (VoxelStats.carve_usec + VoxelStats.split_usec + VoxelStats.mesh_usec + VoxelStats.collision_usec) / 1000.0
	var lines := PackedStringArray([
		"FPS %d   frame %.1f ms   physics %.1f ms" % [
			Engine.get_frames_per_second(),
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		],
		"Voxel bodies %d" % get_tree().get_node_count_in_group(VoxelBody.GROUP),
		"",
		"Last edit: %d voxels, %d chunks, %.2f ms total (peak %.2f ms)" % [
			VoxelStats.voxels_removed, VoxelStats.chunks_rebuilt, edit_ms, VoxelStats.peak_edit_usec / 1000.0,
		],
		"  carve %.2f   mesh %.2f   collision %.2f   split %.2f ms" % [
			VoxelStats.carve_usec / 1000.0, VoxelStats.mesh_usec / 1000.0,
			VoxelStats.collision_usec / 1000.0, VoxelStats.split_usec / 1000.0,
		],
		"Background split work %.2f ms last frame (peak %.2f ms, budget %.1f ms)" % [
			VoxelStats.background_usec / 1000.0, VoxelStats.peak_background_usec / 1000.0,
			VoxelBudget.frame_budget_usec / 1000.0,
		],
		"Pieces cut loose %d" % VoxelStats.pieces_detached,
		"Melted %d pieces, %.1f kg   earned %s total" % [
			VoxelStats.melted_pieces, VoxelStats.melted_kg, Wallet.format(Wallet.total_earned)],
	])
	_label.text = "\n".join(lines)
