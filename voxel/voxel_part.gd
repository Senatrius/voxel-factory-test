@tool
class_name VoxelPart
extends Resource
## A component worth more intact than melted (a compressor, a motor), or a found item.
## Assigned per palette colour in a model source; all voxels with those colours form the part.

@export var display_name := "Part"
## Price in the parts bin when fully intact.
@export var value := 50.0
## Below this fraction of its original voxels the part counts as scrap.
@export_range(0.0, 1.0) var min_integrity := 0.6


## Price at the given integrity (fraction of original voxels left). Damage costs more than its
## share: value scales with the square, and below min_integrity the part is worthless as a part.
func value_at(integrity: float) -> float:
	if integrity < min_integrity:
		return 0.0
	return value * integrity * integrity
