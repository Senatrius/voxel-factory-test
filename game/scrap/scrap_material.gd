@tool
class_name ScrapMaterial
extends VoxelMaterial
## A material that gives slag when it melts. Copper gives the most; rubber, plastic and the like
## burn off for nothing.

## Slag from one 2 cm voxel. Smaller and larger voxels give their share of that by volume.
@export_range(0.0, 1.0, 0.001) var slag_yield := 0.02
