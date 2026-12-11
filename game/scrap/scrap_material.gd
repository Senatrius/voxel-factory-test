@tool
class_name ScrapMaterial
extends VoxelMaterial
## A material with a scrap price. Its voxels melt for the body's value per kg times
## value_multiplier (copper is worth more than steel; rubber and plastic burn off for nothing).

@export var value_multiplier := 1.0
