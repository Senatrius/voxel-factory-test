class_name SlidingPanel
extends Node3D
## Runs a SlidingPanelFeature on one prop: an Interactable over the panel; when used, the
## panel's voxels split off into their own body, which slides along `slide` (the prop's local
## axes) over slide_time, carried along if the prop moves, then is let go to fall.
## Subclasses change which voxels slide and how they are let go (PullOutPart).

signal released(panel: VoxelBody)

var panel_part: VoxelPart
## Slide in the prop's local space (meters).
var slide := Vector3.ZERO
var slide_time := 0.4
## Velocity and spin it gets, on top of the prop's, when let go (the prop's local axes).
var release_velocity := Vector3.ZERO
var release_spin := Vector3.ZERO
var prompt := "Slide off"

var body: VoxelBody
var _interactable: Interactable
var _panel: VoxelBody
## Whoever started the slide (the player), or null.
var _by: Node3D
## The panel's transform relative to the prop when it split off.
var _offset := Transform3D.IDENTITY
var _time := 0.0


func _ready() -> void:
	body = get_parent() as VoxelBody
	_interactable = Interactable.new()
	_interactable.name = "Handle"
	_interactable.prompt = prompt
	var bounds := _handle_bounds()
	if bounds.has_volume():
		_interactable.position = bounds.get_center()
		_interactable.reach = _handle_reach(bounds)
	add_child(_interactable)
	_interactable.interacted.connect(func(by: Node) -> void: start(by as Node3D))
	set_physics_process(false)


## True once the panel has come off (or can't any more).
func is_done() -> bool:
	return _interactable == null or not _interactable.enabled


## Slides the panel off, if it is still there. `by`: who does it (the player), or null.
func start(by: Node3D = null) -> void:
	if _panel != null or is_done():
		return
	var cells := _cells()
	_interactable.enabled = false
	if cells.is_empty():
		return
	_panel = body.split_off(cells)
	if _panel == null:
		return
	_by = by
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
		_panel.linear_velocity = body.linear_velocity + _release_velocity(_panel)
		_panel.angular_velocity = body.angular_velocity + body.global_basis * release_spin
		released.emit(_panel)


## Where the handle goes, in the prop's local space: the panel part's bounds.
func _handle_bounds() -> AABB:
	var slot := body.tags.parts.find(panel_part)
	return body.get_part_bounds().get(slot, AABB())


## How near the crosshair must hit to offer the handle (m).
func _handle_reach(bounds: AABB) -> float:
	return bounds.size.length() * 0.5


## The voxels that slide off (grid indices of the prop).
func _cells() -> PackedInt32Array:
	var slot := body.tags.parts.find(panel_part)
	var cells := PackedInt32Array()
	var parts := body.grid.parts
	var solid := body.grid.cells
	for i in parts.size():
		if parts[i] == slot and solid[i] != VoxelGrid.EMPTY:
			cells.append(i)
	return cells


## Velocity (world, on top of the prop's) the panel gets when let go.
func _release_velocity(_piece: VoxelBody) -> Vector3:
	return body.global_basis * release_velocity
