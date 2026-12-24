class_name SaveContext
extends RefCounted
## What objects need while the level is saved or put back: numbers that stand for bodies (a
## field's junk, the door on a hinge), work to do once everything is back, and how presets and
## transforms are written down.
##
## Anything in the level with state of its own implements
##   save_state(context: SaveContext) -> Dictionary    plain values only: no objects
##   load_state(state: Dictionary, context: SaveContext) -> void    read with get(key, default)
## and joins GROUP in _ready(). Things attached to a prop don't join: their PropFeature saves
## them (AttachSceneFeature calls these on the scene's root).

const GROUP := &"saved"

## Saving: instance id -> number. The numbers start at 1; 0 is no body.
var _numbers: Dictionary[int, int] = {}
var _left_out: Dictionary[int, bool] = {}
## Loading: number -> body.
var _bodies: Dictionary[int, VoxelBody] = {}
var _after: Array[Callable] = []


## Saving: the number that stands for `body` (0 for none).
func id_of(body: VoxelBody) -> int:
	if body == null or not is_instance_valid(body):
		return 0
	var id := body.get_instance_id()
	if not _numbers.has(id):
		_numbers[id] = _numbers.size() + 1
	return _numbers[id]


## Saving: `body` is saved some other way (as a record in its container), not as a body.
func leave_out(body: VoxelBody) -> void:
	_left_out[body.get_instance_id()] = true


func is_left_out(body: VoxelBody) -> bool:
	return _left_out.has(body.get_instance_id())


## Loading: `body` is the one saved under this number.
func add_body(id: int, body: VoxelBody) -> void:
	_bodies[id] = body


## Loading: the body saved under this number, or null if it was not saved (a crumb) or could
## not be made again.
func body_of(id: int) -> VoxelBody:
	return _bodies.get(id)


## Loading: calls `work` once every body and feature is back.
func run_after(work: Callable) -> void:
	_after.append(work)


func finish() -> void:
	for work in _after:
		work.call()
	_after.clear()


## A preset (or other resource file) as text that survives moving the file; "" if it has no
## file of its own.
static func preset_key(preset: Resource) -> String:
	if preset == null or preset.resource_path.is_empty() or preset.resource_path.contains("::"):
		return ""
	return ResourceUID.path_to_uid(preset.resource_path)


## The preset a key stands for, or null (with a warning) if it is gone.
static func load_preset(key: String) -> VoxelBodyPreset:
	var preset := load(key) as VoxelBodyPreset if ResourceLoader.exists(key) else null
	if preset == null:
		push_warning("Save: no prop %s any more; left out" % key)
	return preset


## Position and rotation (nothing in the world is scaled).
static func pack_transform(transform: Transform3D) -> Array:
	return [transform.origin, transform.basis.get_rotation_quaternion()]


static func unpack_transform(packed: Array) -> Transform3D:
	return Transform3D(Basis((packed[1] as Quaternion).normalized()), packed[0])
