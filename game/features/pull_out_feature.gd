@tool
class_name PullOutFeature
extends PropFeature
## Parts seated in a socket that come out by hand, whole: E slides one straight out of its
## socket, then lets it go, tossed towards the player (RAM sticks in a motherboard). Each part is one item (two sticks = two parts with their own colours, so each
## is priced on its own), and each is only there with `chance`: the rest of the sockets spawn
## empty, so a full set is a lucky find. Once out it is an ordinary loose part, intact, so it
## sells at full price.

## The items: parts of the model, mapped in the preset's source.
@export var parts: Array[VoxelPart] = []
## Chance each item is in its socket when the prop spawns.
@export_range(0.0, 1.0) var chance := 0.3
## How far it slides straight out of its socket first, in voxels along the model's axes (it
## must clear the socket and its neighbours).
@export var slide_voxels := Vector3(-3, 0, 0)
@export var slide_time := 0.15
## Speed it is then let go at, on out of the socket (m/s, on top of the prop's velocity). Keep
## the line out of the socket clear in the model.
@export var pull_speed := 1.8
## Added towards whoever pulled it (level) and as much upwards (m/s): it arcs out of the prop
## and lands near them, however the prop is lying.
@export var toss_speed := 0.8
@export var prompt := "Pull out"


func apply(body: VoxelBody) -> void:
	if body.tags == null:
		return
	for part in parts:
		if part == null:
			continue
		var slot := body.tags.parts.find(part)
		if slot <= 0:
			continue
		var cells := PackedInt32Array()
		var part_slots := body.grid.parts
		var solid := body.grid.cells
		for i in part_slots.size():
			if part_slots[i] == slot and solid[i] != VoxelGrid.EMPTY:
				cells.append(i)
		if cells.is_empty():
			continue
		if randf() >= chance:
			body.remove_cells(cells)
			continue
		var item := PullOutPart.new()
		item.name = "PullOut"
		item.cells = cells
		item.slide = slide_voxels * body.voxel_size
		item.slide_time = slide_time
		item.pull_speed = pull_speed
		item.toss_speed = toss_speed
		item.prompt = prompt
		body.add_child(item, true)
