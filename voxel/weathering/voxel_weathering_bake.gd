@tool
class_name VoxelWeatheringBake
extends Resource
## Weathered variants of one preset, saved so the game loads them instead of weathering at
## start-up (see VoxelBodyPreset.bake). Made in the editor; `key` records what it was made
## from, so editor runs re-bake it when the model, the preset or the weathering style changed.

## Fingerprint of the inputs (VoxelWeathering.fingerprint).
@export var key := ""
@export var size := Vector3i.ONE
## Per variant: the grid's cells (palette indices) and the palette they index.
@export var cells: Array[PackedByteArray] = []
@export var palettes: Array[PackedColorArray] = []


func get_variant_count() -> int:
	return mini(cells.size(), palettes.size())


func get_grid(variant: int) -> VoxelGrid:
	var grid := VoxelGrid.new(size)
	grid.cells = cells[variant]
	return grid
