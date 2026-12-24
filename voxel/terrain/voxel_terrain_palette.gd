@tool
class_name VoxelTerrainPalette
extends Resource
## The kinds of ground a VoxelTerrain is made of, in the order its map numbers them.

@export var kinds: Array[VoxelTerrainKind] = []


## One pixel per kind: rgb colour, alpha roughness.
func make_texture() -> ImageTexture:
	var image := Image.create_empty(maxi(kinds.size(), 1), 2, false, Image.FORMAT_RGBA8)
	for i in kinds.size():
		var kind := kinds[i]
		if kind == null:
			continue
		image.set_pixel(i, 0, Color(kind.color, kind.roughness))
		image.set_pixel(i, 1, Color(kind.grain, kind.tone, kind.wet, 1.0))
	return ImageTexture.create_from_image(image)
