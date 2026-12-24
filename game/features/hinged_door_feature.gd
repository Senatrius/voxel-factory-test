@tool
class_name HingedDoorFeature
extends PropFeature
## A door that swings on a hinge: the voxels of door_part become their own body, joined to the
## rest by a hinge, and the player opens and closes it with the interact action. Cut through it
## like anything else. Locked doors don't open; cut them open. On a loose prop the door stays
## part of the prop's body while it is shut (see HingedDoor).

## The part whose voxels form the door (give the door its own colours in the model).
@export var door_part: VoxelPart
## A point on the hinge line, in voxels of the model.
@export var hinge_voxels := Vector3.ZERO
## The hinge line's direction. The door opens by turning around it (right-hand rule): a door on
## the left edge of a front face opens outwards around DOWN, one on the right edge around UP.
@export var hinge_axis := Vector3.DOWN
@export_range(10.0, 180.0) var open_degrees := 105.0
@export var locked := false
## For a locked door: a part on the cabinet (a lock cylinder) that unlocks it once it is mostly
## cut away. Without one a locked door only comes off by cutting through its hinge.
@export var lock_part: VoxelPart
## Hinge friction: the most impulse per physics step the hinge resists turning with once the
## door has stopped, so a door left open stays put instead of drifting back after it bounces off
## its stop; a shove still moves it. 0: swings freely.
@export_range(0.0, 4.0) var hinge_friction := 0.0
## On a loose prop, keep the shut door part of the prop's body (no joint, nothing to jitter)
## until it opens; it goes back once shut and still. Fixed props always hang it on the joint.
@export var merge_when_closed := true


func get_placements() -> Array[Dictionary]:
	var title := "Hinge: %s" % (door_part.display_name if door_part != null else "no part")
	return [{"title": title, "property": &"hinge_voxels", "part": door_part, "axis": hinge_axis, "degrees": open_degrees}]


func apply(body: VoxelBody) -> void:
	if body.tags == null or door_part == null:
		return
	var slot := body.tags.parts.find(door_part)
	if slot <= 0 or body.get_part_count(slot) == 0:
		return
	var door: VoxelBody = null
	if body.anchored or body.freeze or not merge_when_closed:
		var cells := PackedInt32Array()
		var parts := body.grid.parts
		var solid := body.grid.cells
		for i in parts.size():
			if parts[i] == slot and solid[i] != VoxelGrid.EMPTY:
				cells.append(i)
		door = body.split_off(cells)
		if door == null:
			return
	attach(body, _make_hinge(body, door))


## On whichever body the hinge is now: it moves to a piece that took it along.
func save_state(body: VoxelBody, context: SaveContext) -> Variant:
	for node in find_nodes(body):
		var hinge := node as HingedDoor
		if hinge.is_attached():
			return hinge.save_state(context)
	return null


func load_state(body: VoxelBody, state: Dictionary, context: SaveContext) -> void:
	var door := context.body_of(state.get("door", 0))
	if door == null and not state.get("merged", false):
		return
	var hinge := _make_hinge(body, door)
	hinge.restore(state)
	attach(body, hinge)


func _make_hinge(body: VoxelBody, door: VoxelBody) -> HingedDoor:
	var hinge := HingedDoor.new()
	hinge.name = "Hinge"
	hinge.door = door
	hinge.door_part = door_part
	hinge.merges = merge_when_closed
	hinge.open_angle = deg_to_rad(open_degrees)
	hinge.locked = locked
	hinge.lock_part = lock_part
	hinge.friction = hinge_friction
	var axis := hinge_axis.normalized()
	hinge.transform = Transform3D(_basis_with_z(axis), hinge_voxels * body.voxel_size)
	return hinge


## A basis whose Z axis is `axis` (the joint turns around its Z axis).
static func _basis_with_z(axis: Vector3) -> Basis:
	var helper := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	var x := helper.cross(axis).normalized()
	return Basis(x, axis.cross(x), axis)
