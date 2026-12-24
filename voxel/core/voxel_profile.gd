@tool
class_name VoxelProfile
extends RefCounted
## Time spent per section of voxel work, summed until read: for benchmarks and the debug HUD.
## Off by default; when off, begin() and end() cost a bool check.
##   var t := VoxelProfile.begin()
##   ... work ...
##   VoxelProfile.end(&"mesh", t)
## Sections nest (a "rebuild" includes its "mesh"); read the totals with take().

static var enabled := false

static var _usec: Dictionary[StringName, int] = {}
static var _calls: Dictionary[StringName, int] = {}


static func begin() -> int:
	return Time.get_ticks_usec() if enabled else 0


static func end(section: StringName, t0: int) -> void:
	if not enabled:
		return
	_usec[section] = _usec.get(section, 0) + Time.get_ticks_usec() - t0
	_calls[section] = _calls.get(section, 0) + 1


## The totals since the last take(): {section: [usec, calls]}. Resets them.
static func take() -> Dictionary:
	var out := {}
	for section: StringName in _usec:
		out[section] = [_usec[section], _calls[section]]
	_usec.clear()
	_calls.clear()
	return out
