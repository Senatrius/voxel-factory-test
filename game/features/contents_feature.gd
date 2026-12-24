@tool
class_name ContentsFeature
extends PropFeature
## Things to find inside or on top of a prop. The prop becomes a container (ContainerContents)
## with a surface at each of `levels` (or the inside floor); each roll of the table sets one
## item into a free slot of a surface, as `layout` sets things out, seated: it rides along
## until something frees it. Things the player puts in later go into the slots too.

## How a container sets out what it holds.
enum Layout {
	## Packed against the back, then in rows towards the front (shelves, a fridge, a locker).
	ROWS,
	## In the lanes given by `lanes`, filled from the front (a vending machine's spirals).
	LANES,
	## At random spots and angles (a chest, a crate).
	SCATTERED,
}

@export var table: SpawnTable
## Items tried per surface. Each roll can come up empty (the table's empty_chance) or find no
## room.
@export_range(1, 32) var rolls := 1
## Heights (in voxels of the model) of the surfaces to put things on, e.g. the top of each shelf.
## Empty: the inside floor, found from the centre column.
@export var levels: PackedInt32Array = PackedInt32Array()
@export var layout := Layout.SCATTERED
## LANES: the centre column (x, in voxels of the model) of each lane.
@export var lanes: PackedInt32Array = PackedInt32Array()
## Directions (the model's axes) things come out along when taken: +Z for a fridge's front, +Y
## for a chest's top, both ways for open shelving (the one facing the player is used). ROWS
## pack away from the first; LANES pack towards it.
@export var openings: Array[Vector3i] = [Vector3i(0, 0, 1)]
## Whether the prop closes around its contents when its doors are shut (a locker, a safe), so
## they stay put however it moves. Off for open shelves (see ContainerContents).
@export var enclosed := true


func apply(body: VoxelBody) -> void:
	var holder := _add_holder(body)
	if table == null:
		return
	for index in holder.get_surfaces().size():
		for i in rolls:
			var preset := table.pick()
			if preset != null:
				holder.spawn_item(preset, index)


func save_state(body: VoxelBody, context: SaveContext) -> Variant:
	for node in find_nodes(body):
		return (node as ContainerContents).save_state(context)
	return null


func load_state(body: VoxelBody, state: Dictionary, context: SaveContext) -> void:
	_add_holder(body).load_state(state, context)


func _add_holder(body: VoxelBody) -> ContainerContents:
	var holder := ContainerContents.new()
	holder.name = "Contents"
	holder.enclosed = enclosed
	holder.layout = layout
	holder.levels = levels
	holder.lanes = lanes
	holder.openings = openings.duplicate()
	attach(body, holder)
	return holder


func prewarm() -> void:
	if table != null:
		table.prewarm()
