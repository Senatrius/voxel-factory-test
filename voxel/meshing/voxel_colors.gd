@tool
class_name VoxelColors
extends RefCounted
## The colours of a voxel grid as GPU textures, so meshes can merge faces by shape alone.
##
## One 3D texture holds every cell's palette index (R8, one texel per voxel) and a 256 x 1
## texture holds the palette. The shader finds the voxel behind each pixel and looks its colour
## up, instead of the mesh carrying a colour per vertex: weathering gives neighbouring voxels
## different colours, which used to split greedy-merged faces into thousands of small quads.
##
## Colours never change after a body is made (removed voxels have no faces, so stale texels
## are never read). So the textures are made once and shared: by every body spawned from the
## same weathered variant, and by every piece cut from them, each reading at its own offset.

## The brightest glow the palette texture can hold (its alpha is glow / MAX_GLOW).
const MAX_GLOW := 16.0
const SHADER := preload("res://voxel/shaders/voxel.gdshader")

var cells_texture: ImageTexture3D
var palette_texture: ImageTexture

## Some voxels give off light (VoxelPaletteGroup.glow).
var has_glow := false

## Shared by every body at offset zero (all spawned copies): lights on, lights off.
var _base_material: ShaderMaterial
var _base_material_dark: ShaderMaterial
var _impostor_material: StandardMaterial3D
var _counts := PackedInt32Array()
var _palette := PackedColorArray()


## Builds the textures for a grid and its palette (at most 256 colours, index 0 = empty).
static func build(grid: VoxelGrid, palette: PackedColorArray) -> VoxelColors:
	var colors := VoxelColors.new()
	var size := grid.size
	var slices: Array[Image] = []
	var slice_size := size.x * size.y
	for z in size.z:
		var data := grid.cells.slice(z * slice_size, (z + 1) * slice_size)
		slices.append(Image.create_from_data(size.x, size.y, false, Image.FORMAT_R8, data))
	colors.cells_texture = ImageTexture3D.new()
	colors.cells_texture.create(Image.FORMAT_R8, size.x, size.y, size.z, false, slices)
	var image := Image.create_empty(256, 1, false, Image.FORMAT_RGBA8)
	for i in mini(palette.size(), 256):
		# Alpha above 1 is light (VoxelSource.add_glow); the texture's alpha holds only that.
		var c := palette[i]
		var glow := clampf((c.a - 1.0) / MAX_GLOW, 0.0, 1.0)
		image.set_pixel(i, 0, Color(c.r, c.g, c.b, glow))
	colors.palette_texture = ImageTexture.create_from_image(image)
	# How often each colour occurs, for the average colour (native counts, cheap).
	colors._palette = palette
	colors._counts.resize(mini(palette.size(), 256))
	for i in range(1, colors._counts.size()):
		colors._counts[i] = grid.cells.count(i)
		if colors._counts[i] > 0 and palette[i].a > 1.0:
			colors.has_glow = true
	return colors


## The voxels' average colour (in linear light, returned as sRGB), for things seen from afar.
func average_color() -> Color:
	var sum := Vector3.ZERO
	var total := 0
	for i in range(1, _counts.size()):
		if _counts[i] == 0:
			continue
		var c := _palette[i].srgb_to_linear()
		sum += Vector3(c.r, c.g, c.b) * _counts[i]
		total += _counts[i]
	if total == 0:
		return Color.GRAY
	sum /= total
	return Color(sum.x, sum.y, sum.z).linear_to_srgb()


## Plain material in the average colour, for distant stand-in boxes (see VoxelBodyLod).
func impostor_material() -> StandardMaterial3D:
	if _impostor_material == null:
		_impostor_material = StandardMaterial3D.new()
		_impostor_material.albedo_color = average_color()
		_impostor_material.roughness = 0.75
		_impostor_material.metallic = 0.25
	return _impostor_material


## The material for a body whose grid starts at `offset` in this grid. Spawned copies (offset
## zero) share one (two if they glow); each piece gets its own. lit: its glowing voxels are on.
func material_for(offset: Vector3i, lit := true) -> ShaderMaterial:
	var dark := has_glow and not lit
	if offset == Vector3i.ZERO:
		var shared := _base_material_dark if dark else _base_material
		if shared != null:
			return shared
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter(&"voxel_colors", cells_texture)
	material.set_shader_parameter(&"palette", palette_texture)
	material.set_shader_parameter(&"color_offset", offset)
	material.set_shader_parameter(&"palette_glow", MAX_GLOW if has_glow and lit else 0.0)
	if offset == Vector3i.ZERO:
		if dark:
			_base_material_dark = material
		else:
			_base_material = material
	return material
