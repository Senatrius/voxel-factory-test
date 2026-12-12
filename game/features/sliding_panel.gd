class_name SlidingPanel
extends Node3D
## Runs a SlidingPanelFeature on one prop: an Interactable over the panel; when used, the
## panel's voxels split off into their own body, which slides along `slide` (the prop's local
## axes) over slide_time, carried along if the prop moves, then is let go to fall.

signal released(panel: VoxelBody)

var panel_part: VoxelPart
## Slide in the prop's local space (meters).
var slide := Vector3.ZERO
var slide_time := 0.4
var release_velocity := Vector3.ZERO
var release_spin := Vector3.ZERO
var prompt := "Slide off"

var body: VoxelBody
var _slot := 0
var _interactable: Interactable
var _panel: VoxelBody
## The panel's transform relative to the prop when it split off.
var _offset := Transform3D.IDENTITY
var _time := 0.0


func _ready() -> void:
	body = get_parent() as VoxelBody
	_slot = body.tags.parts.find(panel_part)
	_interactable = Interactable.new()
	_interactable.name = "Handle"
	_interactable.prompt = prompt
	var bounds := body.get_part_bounds()
	if bounds.has(_slot):
		_interactable.position = bounds[_slot].get_center()
		_interactable.reach = bounds[_slot].size.length() * 0.5
	add_child(_interactable)
	_interactable.interacted.connect(func(_by: Node) -> void: start())
	set_physics_process(false)


## True once the panel has come off (or was cut away).
func is_done() -> bool:
	return _interactable == null or not _interactable.enabled


## Slides the panel off, if it is still there.
func start() -> void:
	if _panel != null or is_done():
		return
	var cells := PackedInt32Array()
	var parts := body.grid.parts
	var solid := body.grid.cells
	for i in parts.size():
		if parts[i] == _slot and solid[i] != VoxelGrid.EMPTY:
			cells.append(i)
	_interactable.enabled = false
	if cells.is_empty():
		return
	_panel = body.split_off(cells)
	if _panel == null:
		return
	_panel.freeze = true
	_offset = body.global_transform.affine_inverse() * _panel.global_transform
	_time = 0.0
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_panel) or not is_instance_valid(body):
		set_physics_process(false)
		return
	_time += delta
	var done := clampf(_time / slide_time, 0.0, 1.0)
	_panel.global_transform = body.global_transform * Transform3D(Basis.IDENTITY, slide * done) * _offset
	if done >= 1.0:
		set_physics_process(false)
		_panel.freeze = false
		_panel.linear_velocity = body.linear_velocity + body.global_basis * release_velocity
		_panel.angular_velocity = body.angular_velocity + body.global_basis * release_spin
		released.emit(_panel)
