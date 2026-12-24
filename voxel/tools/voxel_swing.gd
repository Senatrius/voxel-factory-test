@tool
class_name VoxelSwing
extends RefCounted
## Whether a door drawn in a model can swing open without its voxels passing through the rest.

const STEP_DEGREES := 5.0
## Voxels this close to the hinge line don't count: something always touches there.
const HINGE_RADIUS := 2.0


## Turns the door's voxels around the hinge (right-hand rule) up to `degrees`. Returns
## { angle: where it first cuts into the rest (-1: it doesn't), voxels: how many at worst }.
static func check(grid: VoxelGrid, door_slots: Array, hinge: Vector3, axis: Vector3, degrees: float) -> Dictionary:
	var door := PackedVector3Array()
	for i in grid.cells.size():
		if grid.cells[i] == VoxelGrid.EMPTY or not door_slots.has(int(grid.cells[i])):
			continue
		var p := Vector3(grid.position_of(i)) + Vector3.ONE * 0.5 - hinge
		if p.slide(axis).length() > HINGE_RADIUS:
			door.append(p)
	var result := {"angle": -1.0, "voxels": 0}
	var angle := STEP_DEGREES
	while angle <= degrees + 0.01:
		var turn := Basis(axis, deg_to_rad(angle))
		var hits := 0
		for p in door:
			var cell := Vector3i((turn * p + hinge).floor())
			if not grid.is_inside(cell):
				continue
			var slot := int(grid.get_cell(cell))
			if slot != VoxelGrid.EMPTY and not door_slots.has(slot):
				hits += 1
		if hits > 0:
			if result.angle < 0.0:
				result.angle = angle
			result.voxels = maxi(result.voxels, hits)
		angle += STEP_DEGREES
	return result
