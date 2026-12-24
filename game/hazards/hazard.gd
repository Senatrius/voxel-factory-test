class_name Hazard
extends Node3D
## Something dangerous inside a prop: fuel, ammunition, pressurised gas. Attach a hazard scene to
## the prop with AttachSceneFeature (it becomes a child of the VoxelBody).
##
## Heat makes it build pressure: while the hottest voxel of `part` is above trigger_heat,
## pressure rises (faster the hotter it is), and falls slowly when it cools. Past
## warning_pressure it warns (warning_effect shows, the body shudders); at 1 it goes off. Blasts
## nearby add pressure directly (chain reactions). Cutting into `part` is a breach; what that
## does depends on the hazard (_on_breach).
##
## Subclasses implement _go_off() and may override _on_breach().

signal warning_started
signal went_off

const GROUP := &"hazards"

## The dangerous part of the model (its colours, mapped in the preset's source).
@export var part: VoxelPart
## Heat (0..1) of the hottest part voxel above which pressure builds.
@export_range(0.0, 1.0) var trigger_heat := 0.4
## Pressure gained per second when the part is at melting heat (1 = goes off).
@export var pressure_rate := 0.6
## Pressure lost per second while below trigger_heat.
@export var pressure_relief := 0.1
@export_range(0.0, 1.0) var warning_pressure := 0.35
## Shown while warning (steam from a valve, a hiss). Optional.
@export var warning_effect: Node3D
## How hard the body shudders while warning (N·s per kick).
@export var shudder := 0.6

var pressure := 0.0
var warning := false
## True once it has gone off (or used itself up); it does nothing more.
var spent := false
var body: VoxelBody

var _slot := 0
## Chunks that hold part voxels, where heat is read.
var _chunks := PackedInt32Array()


func _ready() -> void:
	add_to_group(GROUP)
	body = get_parent() as VoxelBody
	if body == null:
		push_warning("Hazard '%s' must be attached to a VoxelBody." % name)
		spent = true
		return
	if body.tags != null and part != null:
		_slot = body.tags.parts.find(part)
	var seen: Dictionary[int, bool] = {}
	var parts := body.grid.parts
	for i in parts.size():
		if (_slot <= 0 or parts[i] == _slot) and body.grid.cells[i] != VoxelGrid.EMPTY:
			seen[body.chunks.index_of_cell(body.grid.position_of(i))] = true
	_chunks = PackedInt32Array(seen.keys())
	body.voxels_removed.connect(_on_voxels_removed)
	if warning_effect != null:
		warning_effect.visible = false


func _physics_process(delta: float) -> void:
	if spent:
		return
	if not is_instance_valid(body) or body.is_queued_for_deletion():
		queue_free()
		return
	if pressure <= 0.0 and not body.heat.is_hot():
		return
	var heat := get_part_heat()
	if heat > trigger_heat:
		pressure += pressure_rate * (heat - trigger_heat) / (1.0 - trigger_heat) * delta
	else:
		pressure = maxf(pressure - pressure_relief * delta, 0.0)
	_set_warning(pressure >= warning_pressure)
	if warning and shudder > 0.0 and not body.freeze:
		var kick := Vector3(randf_range(-1, 1), randf_range(0, 1), randf_range(-1, 1)) * shudder * pressure
		body.apply_impulse(kick, Vector3(randf_range(-0.1, 0.1), 0.0, randf_range(-0.1, 0.1)))
	if pressure >= 1.0:
		go_off()


## Heat of the hottest part voxel (approximately; per chunk).
func get_part_heat() -> float:
	var hottest := 0.0
	for ci in _chunks:
		hottest = maxf(hottest, body.heat.get_chunk_peak(ci))
	return hottest


## Adds pressure from outside, e.g. a blast nearby.
func shock(amount: float) -> void:
	if not spent:
		pressure += amount


func go_off() -> void:
	if spent:
		return
	spent = true
	_set_warning(false)
	_go_off()
	went_off.emit()


## The live hazard attached to a body, or null.
static func find_on(target: Node) -> Hazard:
	if target == null:
		return null
	for child in target.get_children():
		var hazard := child as Hazard
		if hazard != null and not hazard.spent:
			return hazard
	return null


## World position of the middle of the part's voxels still in this body.
func get_part_center() -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	var parts := body.grid.parts
	var cells := body.grid.cells
	for i in parts.size():
		if cells[i] != VoxelGrid.EMPTY and (_slot <= 0 or parts[i] == _slot):
			sum += Vector3(body.grid.position_of(i))
			count += 1
	if count == 0:
		return body.global_transform * body.center_of_mass
	return body.to_global((sum / count + Vector3.ONE * 0.5) * body.voxel_size)


## World position of a grid cell's center.
func cell_position(index: int) -> Vector3:
	return body.to_global((Vector3(body.grid.position_of(index)) + Vector3.ONE * 0.5) * body.voxel_size)


## The bang. Override.
func _go_off() -> void:
	pass


## The part was cut into at `point`; `outward` points from the part's middle to the hole.
## Default: go off.
func _on_breach(_point: Vector3, _outward: Vector3) -> void:
	go_off()


func _on_voxels_removed(cells: PackedInt32Array) -> void:
	if spent:
		return
	var parts := body.grid.parts
	for idx in cells:
		if _slot <= 0 or parts[idx] == _slot:
			var point := cell_position(idx)
			var outward := (point - get_part_center()).normalized()
			_on_breach(point, outward)
			return


func _set_warning(value: bool) -> void:
	if value == warning:
		return
	warning = value
	if warning_effect != null:
		warning_effect.visible = value
	if value:
		warning_started.emit()


## One that is going off right now (a jet, popping ammunition) is saved as used up.
func save_state(_context: SaveContext) -> Dictionary:
	return {"pressure": pressure, "spent": spent}


func load_state(state: Dictionary, _context: SaveContext) -> void:
	pressure = state.get("pressure", 0.0)
	spent = spent or state.get("spent", false)
