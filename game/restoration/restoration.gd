class_name Restoration
extends Node3D
## Rebuilds a wrecked machine in place, section by section. RestorationFeature adds it to the
## prop's body and leaves the sections' voxels out; the first section still missing glows as a
## ghost. Once started (E on the wreck, or its console) the voxels come back one after another,
## white-hot and cooling, paid for with slag as they go: without slag it waits for more, and it
## can be paused at any time. Nothing is built into the player or loose things: it waits until
## they are out of the way.
##
## What is built is the prop's real body (VoxelBody.restore_cells), so a half-built machine is
## solid, and saved like any body with voxels missing.

## A section is next to be built.
signal section_started(index: int)
signal section_finished(index: int)
## The last section is done.
signal restored

const GHOST_SHADER := preload("res://game/restoration/restoration_ghost.gdshader")
## Heat of a voxel the moment it is built.
const FRESH_HEAT := 0.9
## Voxels are built in batches, this many seconds apart: each one rebuilds the chunks it touches.
const BATCH_INTERVAL := 0.08
## Seconds between checks for something in the way.
const CLEARANCE_INTERVAL := 0.2
## How far above what is built things may not be (m). The rest of the section is checked as it
## gets there.
const CLEARANCE_HEIGHT := 0.3

var sections: Array[RestorationSection] = []
## Per section, the grid indices of its voxels in building order. Not needed once restored.
var cells: Array = []
## The section being built or next to build; sections.size() when all are done.
var current := 0
## Whether it is building (it may be waiting: get_status()).
var running := false:
	set(value):
		running = value and not is_restored()
		_update_prompt()

var body: VoxelBody

var _building := false
var _built := 0
var _owed := 0.0
var _batch_timer := 0.0
var _clearance_timer := 0.0
var _short_of_slag := false
var _blocker := ""
var _ghosts: Dictionary[int, MeshInstance3D] = {}
var _handle: Interactable
var _light: OmniLight3D


## The restoration on `prop`, or null: it was never a wreck.
static func find_on(prop: Node) -> Restoration:
	for child in prop.get_children():
		if child is Restoration:
			return child
	return null


func _ready() -> void:
	body = get_parent() as VoxelBody
	set_physics_process(not is_restored())
	if is_restored():
		return
	_handle = Interactable.new()
	_handle.name = "Handle"
	_handle.interacted.connect(func(_by: Node) -> void: running = not running)
	add_child(_handle)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.55, 0.2)
	_light.light_energy = 0.0
	_light.omni_range = 2.5
	add_child(_light)
	_enter_section()


func is_restored() -> bool:
	return current >= sections.size()


## Whether voxels are going down right now.
func is_building() -> bool:
	return _building


func get_section() -> RestorationSection:
	return sections[current] if not is_restored() else null


## 0..1 of a section.
func get_progress(index: int) -> float:
	if index != current or is_restored():
		return 1.0 if index < current else 0.0
	var total := (cells[current] as PackedInt32Array).size()
	return float(_built) / total if total > 0 else 1.0


## Slag the current section still takes.
func get_slag_left() -> int:
	return ceili(get_section().cost - _price_of(_built)) if not is_restored() else 0


## One line for the player: what it is doing or waiting for.
func get_status() -> String:
	if is_restored():
		return "Restored."
	if not running:
		return "Ready to rebuild." if _built == 0 else "Paused at %d%%." % floori(get_progress(current) * 100.0)
	if _blocker != "":
		return _blocker
	if _short_of_slag:
		return "Waiting for slag: %s more." % Slag.format(get_slag_left())
	return "Rebuilding %d%%" % floori(get_progress(current) * 100.0)


## Builds everything at once for nothing (tests, debugging).
func finish_now() -> void:
	while not is_restored():
		body.restore_cells(cells[current])
		_finish_section()


func save_state() -> Dictionary:
	return {"section": current, "running": running}


func _physics_process(delta: float) -> void:
	if is_restored():
		return
	var working := false
	if running:
		_check_clearance(delta)
		if _blocker == "":
			working = _build(delta)
	_building = working and not is_restored()
	_light.light_energy = move_toward(_light.light_energy, randf_range(1.6, 2.6) if working else 0.0, delta * 20.0)


## True while voxels are going down.
func _build(delta: float) -> bool:
	var section := get_section()
	var order: PackedInt32Array = cells[current]
	_owed += delta * order.size() / section.seconds
	_batch_timer += delta
	if _batch_timer < BATCH_INTERVAL:
		return not _short_of_slag
	_batch_timer = 0.0
	var count := mini(floori(_owed), order.size() - _built)
	var affordable := _affordable(count)
	_short_of_slag = affordable < count
	# What there was no slag for is not made up for later.
	_owed = _owed - count if affordable == count else 0.0
	if affordable > 0:
		Slag.spend(_price_of(_built + affordable) - _price_of(_built))
		body.restore_cells(order.slice(_built, _built + affordable), FRESH_HEAT)
		_built += affordable
		_light.global_position = _cell_position(order[_built - 1])
		_update_ghost()
	if _built >= order.size():
		_finish_section()
	return affordable > 0


## Slag that the first `count` voxels of the current section cost.
func _price_of(count: int) -> float:
	var total := (cells[current] as PackedInt32Array).size()
	return float(get_section().cost) * count / total if total > 0 else 0.0


## How many more voxels, up to `count`, there is slag for.
func _affordable(count: int) -> int:
	var paid := _price_of(_built)
	if _price_of(_built + count) - paid <= Slag.amount + Slag.TOLERANCE:
		return count
	var total := (cells[current] as PackedInt32Array).size()
	return clampi(floori((paid + Slag.amount) * total / get_section().cost) - _built, 0, count)


func _finish_section() -> void:
	var done := current
	current += 1
	_blocker = ""
	_short_of_slag = false
	if _ghosts.has(done):
		_ghosts[done].queue_free()
		_ghosts.erase(done)
	running = false
	section_finished.emit(done)
	if is_restored():
		_handle.enabled = false
		_light.light_energy = 0.0
		set_physics_process(false)
		restored.emit()
		return
	_enter_section()


## Works out how far the current section is (all of it is missing, unless a save says otherwise),
## and shows its ghost.
func _enter_section() -> void:
	if is_restored():
		return
	var order: PackedInt32Array = cells[current]
	_built = 0
	var solid := body.grid.cells
	# Built strictly in order, so what is there is a run at the start.
	while _built < order.size() and solid[order[_built]] != VoxelGrid.EMPTY:
		_built += 1
	_owed = 0.0
	_make_ghost(current)
	_update_ghost()
	_update_prompt()
	section_started.emit(current)


func _update_prompt() -> void:
	if _handle == null or is_restored():
		return
	var section := get_section()
	_handle.prompt = "Pause rebuilding" if running \
			else "Rebuild %s · %s slag" % [section.title.to_lower(), Slag.format(get_slag_left())]


## Looks for the player or loose things where the next voxels go.
func _check_clearance(delta: float) -> void:
	_clearance_timer -= delta
	if _clearance_timer > 0.0:
		return
	_clearance_timer = CLEARANCE_INTERVAL
	_blocker = ""
	var order: PackedInt32Array = cells[current]
	var y := body.grid.position_of(order[mini(_built, order.size() - 1)]).y
	var layers := ceili(CLEARANCE_HEIGHT / body.voxel_size)
	var params := PhysicsShapeQueryParameters3D.new()
	params.exclude = [body.get_rid()]
	var shape := BoxShape3D.new()
	params.shape = shape
	for box in get_section().boxes:
		var lo := box.position.max(Vector3(box.position.x, y, box.position.z))
		var hi := box.end.min(Vector3(box.end.x, y + layers, box.end.z))
		if hi.y <= lo.y:
			continue
		# A little in from the outline, so what only touches it is not in the way.
		shape.size = ((hi - lo) * body.voxel_size - Vector3.ONE * 0.04).max(Vector3.ONE * 0.01)
		params.transform = body.global_transform * Transform3D(Basis.IDENTITY, (lo + hi) * 0.5 * body.voxel_size)
		for hit in get_world_3d().direct_space_state.intersect_shape(params):
			if hit.collider is Player:
				_blocker = "Step back: you are in the way."
				return
			var loose := hit.collider as RigidBody3D
			if loose != null and not loose.freeze:
				_blocker = "Something is in the way: clear it out."


func _cell_position(idx: int) -> Vector3:
	return body.to_global((Vector3(body.grid.position_of(idx)) + Vector3.ONE * 0.5) * body.voxel_size)


## The missing voxels of a section as one mesh.
func _make_ghost(index: int) -> void:
	if _ghosts.has(index):
		return
	var order: PackedInt32Array = cells[index]
	if order.is_empty():
		return
	var lo := Vector3i.MAX
	var hi := Vector3i.MIN
	for idx in order:
		var p := body.grid.position_of(idx)
		lo = lo.min(p)
		hi = hi.max(p)
	var grid := VoxelGrid.new(hi - lo + Vector3i.ONE)
	var shown := grid.cells
	for idx in order:
		shown[grid.index_of(body.grid.position_of(idx) - lo)] = 1
	grid.cells = shown
	var ghost := MeshInstance3D.new()
	ghost.name = "Ghost"
	ghost.mesh = VoxelChunkMesher.build_mesh(grid)
	var material := ShaderMaterial.new()
	material.shader = GHOST_SHADER
	ghost.material_override = material
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.position = Vector3(lo) * body.voxel_size
	ghost.scale = Vector3.ONE * body.voxel_size
	add_child(ghost)
	ghost.set_meta(&"bottom", lo.y)
	_ghosts[index] = ghost


## The ghost ends where the built part begins.
func _update_ghost() -> void:
	var ghost: MeshInstance3D = _ghosts.get(current)
	var order: PackedInt32Array = cells[current]
	if ghost == null or _built >= order.size():
		return
	var layer: int = body.grid.position_of(order[_built]).y - ghost.get_meta(&"bottom")
	ghost.set_instance_shader_parameter(&"built_layers", float(layer))
