@tool
class_name SpawnTable
extends Resource
## A weighted random choice of presets: what a junk field drops in, what a locker holds.

@export var entries: Array[SpawnTableEntry] = []
## Chance that pick() returns nothing (an empty locker).
@export_range(0.0, 1.0) var empty_chance := 0.0


## A random preset by weight, or null (empty_chance, or an empty table).
func pick() -> VoxelBodyPreset:
	if randf() < empty_chance:
		return null
	var total := 0.0
	for entry in entries:
		total += entry.weight
	if total <= 0.0:
		return null
	var roll := randf() * total
	for entry in entries:
		roll -= entry.weight
		if roll <= 0.0:
			return entry.preset
	return entries.back().preset


func get_presets() -> Array[VoxelBodyPreset]:
	var presets: Array[VoxelBodyPreset] = []
	for entry in entries:
		if entry.preset != null:
			presets.append(entry.preset)
	return presets


## Prewarms every preset in the table, and whatever can be found inside them.
func prewarm() -> void:
	for preset in get_presets():
		preset.prewarm()
		var scrap := preset as ScrapPreset
		if scrap != null and scrap.contents != null and scrap.contents != self:
			scrap.contents.prewarm()
