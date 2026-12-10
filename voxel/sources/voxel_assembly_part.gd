@tool
class_name VoxelAssemblyPart
extends Resource
## One module placed inside a VoxelAssemblySource, on the shared voxel grid.

@export var model: VoxelModelData
## Offset of the part's minimum corner, in voxels (after rotation).
@export var offset := Vector3i.ZERO
## Quarter turns around the Y axis.
@export_range(0, 3) var quarter_turns_y := 0
