class_name VoxelBudget
extends RefCounted
## Shared per-physics-frame time budget for background voxel work (split search, building cut
## pieces). All bodies draw from the same budget, so many busy bodies cannot add up to a stutter.

## Microseconds of background work allowed per physics frame.
static var frame_budget_usec := 4000

static var _frame := -1
static var _deadline := 0
static var _used_this_frame := 0


## Deadline (Time.get_ticks_usec() value) for the current physics frame.
static func deadline() -> int:
	var frame := Engine.get_physics_frames()
	if frame != _frame:
		_frame = frame
		_deadline = Time.get_ticks_usec() + frame_budget_usec
		VoxelStats.background_usec = _used_this_frame
		_used_this_frame = 0
	return _deadline


static func has_time() -> bool:
	return Time.get_ticks_usec() < deadline()


static func report_used(usec: int) -> void:
	_used_this_frame += usec
