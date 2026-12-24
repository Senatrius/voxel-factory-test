class_name VoxelMovingPart
extends MeshInstance3D
## A part of a body's model that moves on its own: a gantry on its rails, a lever. The part is
## painted in the model like any other; take() lifts its voxels out of the body and draws them
## as a mesh with the body's own colours and wear, in the place they were. It has no collision
## and can't be cut: for fixtures.
##
## Its position is where the part was painted, measured from the body's origin (the model's
## corner): put it under a node that starts there, and move that node.

var _body: VoxelBody
var _offset := Vector3i.ZERO


## The moving part made of `part`'s voxels, lifted out of `body`, or null if the model has none.
## See above for where to add it.
static func take(body: VoxelBody, part: VoxelPart) -> VoxelMovingPart:
	if body.original == null or body.original.tags == null or part == null:
		return null
	var slot := body.original.tags.parts.find(part)
	if slot <= 0:
		return null
	var source := body.original.grid
	var cells := PackedInt32Array()
	var lo := Vector3i.MAX
	var hi := Vector3i.MIN
	var at := source.parts.find(slot)
	while at >= 0:
		if source.cells[at] != VoxelGrid.EMPTY:
			cells.append(at)
			var p := source.position_of(at)
			lo = lo.min(p)
			hi = hi.max(p)
		at = source.parts.find(slot, at + 1)
	if cells.is_empty():
		return null
	var grid := VoxelGrid.new(hi - lo + Vector3i.ONE)
	for idx in cells:
		grid.set_cell(source.position_of(idx) - lo, source.cells[idx])
	body.lift_cells(cells)
	var out := VoxelMovingPart.new()
	out.name = part.display_name.to_pascal_case()
	out._body = body
	out._offset = lo
	out.mesh = VoxelChunkMesher.build_mesh(grid)
	# The mesh is in voxels from the part's corner; the node works in meters from the body's.
	out.scale = Vector3.ONE * body.voxel_size
	out.position = Vector3(lo) * body.voxel_size
	out._update_lights(body.is_lit())
	body.lit_changed.connect(out._update_lights)
	return out


func _update_lights(lit: bool) -> void:
	material_override = _body.colors.material_for(_offset, lit)
