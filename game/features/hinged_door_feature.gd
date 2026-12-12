@tool
class_name HingedDoorFeature
extends PropFeature
## A door that swings on a hinge: the voxels of door_part become their own body, joined to the
## rest by a hinge, and the player opens and closes it with the interact action. Cut through it
## like anything else. Locked doors don't open; cut them open.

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


func apply(body: VoxelBody) -> void:
	if body.tags == null or door_part == null:
		return
	var slot := body.tags.parts.find(door_part)
	if slot <= 0:
		return
	var cells := PackedInt32Array()
	var parts := body.grid.parts
	var solid := body.grid.cells
	for i in parts.size():
		if parts[i] == slot and solid[i] != VoxelGrid.EMPTY:
			cells.append(i)
	var door := body.split_off(cells)
	if door == null:
		return
	var hinge := HingedDoor.new()
	hinge.name = "Hinge"
	hinge.door = door
	hinge.open_angle = deg_to_rad(open_degrees)
	hinge.locked = locked
	hinge.lock_part = lock_part
	hinge.friction = hinge_friction
	var axis := hinge_axis.normalized()
	hinge.transform = Transform3D(_basis_with_z(axis), hinge_voxels * body.voxel_size)
	body.add_child(hinge)


## A basis whose Z axis is `axis` (the joint turns around its Z axis).
static func _basis_with_z(axis: Vector3) -> Basis:
	var helper := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	var x := helper.cross(axis).normalized()
	return Basis(x, axis.cross(x), axis)
