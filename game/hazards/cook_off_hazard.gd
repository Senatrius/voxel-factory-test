class_name CookOffHazard
extends Hazard
## Goes off as a string of small pops over a few seconds: ammunition cooking off. Each pop is a
## small blast somewhere in the part, and kicks the box around.

@export var pop: BlastDef
@export var pop_count := 16
## Seconds the whole string takes.
@export var duration := 4.0
## Kick per pop on the box itself (N·s).
@export var kick := 4.0

var _pops_left := 0
var _timer := 0.0
## The part's cells when it went off; pops pick from those still there.
var _cells := PackedInt32Array()


func _go_off() -> void:
	_pops_left = pop_count
	_timer = 0.0
	_cells = PackedInt32Array()
	var parts := body.grid.parts
	var cells := body.grid.cells
	for i in cells.size():
		if cells[i] != VoxelGrid.EMPTY and (_slot <= 0 or parts[i] == _slot):
			_cells.append(i)


func _physics_process(delta: float) -> void:
	super(delta)
	if _pops_left <= 0 or not is_instance_valid(body):
		return
	_timer -= delta
	if _timer > 0.0:
		return
	# Uneven gaps sound and look more like a cook-off than a metronome.
	_timer = randf_range(0.3, 1.7) * duration / pop_count
	_pops_left -= 1
	var cell := _random_part_cell()
	if cell < 0:
		_pops_left = 0
		return
	var point := cell_position(cell)
	Blast.detonate(body.get_parent(), point, pop)
	if is_instance_valid(body) and not body.freeze and not body.is_queued_for_deletion():
		var direction := Vector3(randf_range(-1, 1), randf_range(0.3, 1.0), randf_range(-1, 1)).normalized()
		body.apply_impulse(direction * kick, point - body.global_position)


func _random_part_cell() -> int:
	if body.is_queued_for_deletion():
		return -1
	var cells := body.grid.cells
	while not _cells.is_empty():
		var pick := randi() % _cells.size()
		var idx := _cells[pick]
		if cells[idx] != VoxelGrid.EMPTY:
			return idx
		_cells.remove_at(pick)
	return -1
