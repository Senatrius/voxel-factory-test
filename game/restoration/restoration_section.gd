@tool
class_name RestorationSection
extends Resource
## One piece of a wrecked machine that is rebuilt in one go (see Restoration).

@export var title := ""
@export_multiline var description := ""
## The voxels that belong to it: everything of the model inside these boxes (position and size in
## voxels). A voxel in the boxes of several sections belongs to the first of them.
@export var boxes: Array[AABB] = []
## Slag it takes, all told.
@export_range(0, 1000000) var cost := 1000
## Seconds it takes when there is slag enough.
@export_range(0.1, 600.0, 0.1) var seconds := 10.0
## Leaves stumps up to this many voxels high along the bottom of its boxes, where something
## solid holds them up: broken off, rather than sawn off.
@export_range(0, 64) var ragged := 0
