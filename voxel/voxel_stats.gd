class_name VoxelStats
extends RefCounted
## Timings from the most recent edit, read by the debug HUD. All times in microseconds.

static var carve_usec := 0
static var split_usec := 0
static var mesh_usec := 0
static var collision_usec := 0
static var chunks_rebuilt := 0
static var voxels_removed := 0
static var pieces_detached := 0
static var peak_edit_usec := 0
## Background split work done in the previous physics frame, and the most ever done in one frame.
static var background_usec := 0
static var peak_background_usec := 0
static var melted_kg := 0.0
static var melted_pieces := 0


static func record_edit(carve: int, split: int, mesh: int, collision: int, chunks: int, removed: int) -> void:
	carve_usec = carve
	split_usec = split
	mesh_usec = mesh
	collision_usec = collision
	chunks_rebuilt = chunks
	voxels_removed = removed
	peak_edit_usec = maxi(peak_edit_usec, carve + split + mesh + collision)
