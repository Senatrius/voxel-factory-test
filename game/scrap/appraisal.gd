class_name Appraisal
extends RefCounted
## What scrap is worth. The one place prices are worked out, for the crucible, the torch's slag,
## the parts bin, the HUD and the floating value text.
##
## All prices here are base prices; Wallet.earn() and Wallet.sale_price() add upgrades.
## - Melt value: per voxel, the body's value per kg (ScrapPreset) times its material's
##   multiplier (ScrapMaterial).
## - Parts (ScrapPart) are worth their price_at(integrity), but only once cut free: part voxels
##   must make up at least SALVAGED_SHARE of the body. A whole AC unit is not a compressor.
## - The parts bin pays for freed parts, plus BIN_SCRAP_RATE of the melt value of everything.

## Part voxels must be at least this share of a body for its parts to sell as parts.
const SALVAGED_SHARE := 0.5
## The parts bin pays this fraction of melt value, so plain scrap belongs in the crucible.
const BIN_SCRAP_RATE := 0.3
## Pieces holding less than this much of a part don't list it.
const MIN_LISTED_INTEGRITY := 0.05
## Value per kg for bodies not spawned from a ScrapPreset.
const DEFAULT_VALUE_PER_KG := 1.0


static func value_per_kg(body: VoxelBody) -> float:
	var scrap := body.preset as ScrapPreset
	return scrap.value_per_kg if scrap != null else DEFAULT_VALUE_PER_KG


## Melt value of one voxel of the given material slot (0 = the body's default material).
static func voxel_value(body: VoxelBody, material_slot := 0) -> float:
	return body.get_voxel_mass() * value_per_kg(body) * _material_multipliers(body)[material_slot]


## Melt value of the whole body.
static func melt_value(body: VoxelBody) -> float:
	var base := body.get_voxel_mass() * value_per_kg(body)
	var multipliers := _material_multipliers(body)
	var total := 0.0
	for slot in multipliers.size():
		total += body.get_material_count(slot) * multipliers[slot]
	return total * base


## Melt value of the given cells of the body's grid. Works on cells already removed (melted or
## cut), since their materials stay recorded.
static func cells_value(body: VoxelBody, cells: PackedInt32Array) -> float:
	var base := body.get_voxel_mass() * value_per_kg(body)
	if not body.grid.has_tags():
		return cells.size() * base
	var multipliers := _material_multipliers(body)
	var materials := body.grid.materials
	var total := 0.0
	for idx in cells:
		total += multipliers[materials[idx]]
	return total * base


## Slag the cells give when melted: one unit per metal voxel (a material worth something
## melted). Plastic, glass, rubber, paper give none.
static func slag_units(body: VoxelBody, cells: PackedInt32Array) -> int:
	if value_per_kg(body) <= 0.0:
		return 0
	if not body.grid.has_tags():
		return cells.size()
	var multipliers := _material_multipliers(body)
	var materials := body.grid.materials
	var units := 0
	for idx in cells:
		if multipliers[materials[idx]] > 0.0:
			units += 1
	return units


## Part slots of the body that are salvage (ScrapPart): what careful tools leave intact.
static func salvage_slots(body: VoxelBody) -> PackedInt32Array:
	var out := PackedInt32Array()
	if body.tags == null:
		return out
	for slot in range(1, body.tags.parts.size()):
		if body.tags.parts[slot] is ScrapPart:
			out.append(slot)
	return out


## Every part the body holds a noticeable share of.
static func parts(body: VoxelBody) -> Array[PartCondition]:
	var out: Array[PartCondition] = []
	if body.tags == null:
		return out
	for slot in range(1, body.tags.parts.size()):
		var part := body.tags.parts[slot] as ScrapPart
		var integrity := body.get_part_integrity(slot)
		if part != null and integrity > MIN_LISTED_INTEGRITY:
			out.append(PartCondition.new(part, integrity))
	return out


## True once the body's parts have been cut free (see SALVAGED_SHARE). Only ScrapParts count;
## other parts (a door, a fuel tank) are worth nothing on their own.
static func is_salvaged(body: VoxelBody) -> bool:
	if body.tags == null:
		return false
	var part_voxels := 0
	for slot in range(1, body.tags.parts.size()):
		if body.tags.parts[slot] is ScrapPart:
			part_voxels += body.get_part_count(slot)
	return part_voxels > 0 and part_voxels >= body.solid_count * SALVAGED_SHARE


## What the body's parts fetch in the parts bin (0 until they are cut free).
static func salvage_value(body: VoxelBody) -> float:
	if not is_salvaged(body):
		return 0.0
	var total := 0.0
	for condition in parts(body):
		total += condition.price()
	return total


## What the parts bin pays for the body.
static func bin_value(body: VoxelBody) -> float:
	return salvage_value(body) + melt_value(body) * BIN_SCRAP_RATE


## The most valuable freed part in the body, or null.
static func best_part(body: VoxelBody) -> PartCondition:
	if not is_salvaged(body):
		return null
	var best: PartCondition = null
	for condition in parts(body):
		if condition.price() > 0.0 and (best == null or condition.part.value > best.part.value):
			best = condition
	return best


## "Compressor 92%" for a freed part, otherwise the body's name.
static func label(body: VoxelBody) -> String:
	var best := best_part(body)
	return best.describe() if best != null else body.get_display_name()


## Value multiplier per material slot of the body (slot 0, the default material, is 1).
static func _material_multipliers(body: VoxelBody) -> PackedFloat32Array:
	var out := PackedFloat32Array([1.0])
	if body.tags == null:
		return out
	for slot in range(1, body.tags.materials.size()):
		var material := body.tags.materials[slot] as ScrapMaterial
		out.append(material.value_multiplier if material != null else 1.0)
	return out


## How much of one part a body holds.
class PartCondition:
	var part: ScrapPart
	## Fraction of the part's original voxels still there.
	var integrity: float

	func _init(p_part: ScrapPart, p_integrity: float) -> void:
		part = p_part
		integrity = p_integrity

	## Base price in the parts bin (0 if too damaged).
	func price() -> float:
		return part.price_at(integrity)

	func is_intact_enough() -> bool:
		return integrity >= part.min_integrity

	## "Compressor 92%"
	func describe() -> String:
		return "%s %d%%" % [part.display_name, roundi(integrity * 100.0)]
