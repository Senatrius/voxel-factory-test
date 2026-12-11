@tool
class_name ScrapPart
extends VoxelPart
## A component worth more intact than melted (a compressor, a motor), or a found item.
## Sold in the parts bin once it is cut free; see Appraisal.

## Price when fully intact.
@export var value := 50.0
## Below this fraction of its original voxels the part is scrap, worth nothing as a part.
@export_range(0.0, 1.0) var min_integrity := 0.6


## Price at the given integrity (fraction of original voxels left). Damage costs more than its
## share: price scales with the square.
func price_at(integrity: float) -> float:
	if integrity < min_integrity:
		return 0.0
	return value * integrity * integrity
