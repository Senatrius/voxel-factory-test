class_name Appraisal
extends RefCounted
## What scrap is worth. The one place it is worked out, for the crucible, the torch's beads, the
## parts bin, the HUD and the floating text.
##
## Two things come out of scrap, and they don't mix:
## - Metal melts into slag, which builds things. Each voxel gives its material's slag_yield
##   (ScrapMaterial), plain steel STEEL_YIELD.
## - Parts (ScrapPart) sell for money in the parts bin, at their price_at(integrity), but only
##   once cut free: part voxels must make up at least SALVAGED_SHARE of the body. A whole AC unit
##   is not a compressor. Prices here are base prices; Wallet.earn() and sale_price() add upgrades.

## Part voxels must be at least this share of a body for its parts to sell as parts.
const SALVAGED_SHARE := 0.5
## Pieces holding less than this much of a part don't list it.
const MIN_LISTED_INTEGRITY := 0.05
## Slag from one 2 cm voxel of a body's own metal (voxels without a ScrapMaterial).
const STEEL_YIELD := 0.02
## The voxel size (m) that yields are given for.
const YIELD_VOXEL_SIZE := 0.02


## Slag in the whole body.
static func slag_in(body: VoxelBody) -> float:
	var yields := _slag_yields(body)
	if body.tags == null:
		return body.solid_count * yields[0]
	var total := 0.0
	for slot in yields.size():
		total += body.get_material_count(slot) * yields[slot]
	return total


## Slag the given cells of the body's grid give. Works on cells already removed (melted or cut),
## since their materials stay recorded.
static func slag_from(body: VoxelBody, cells: PackedInt32Array) -> float:
	var yields := _slag_yields(body)
	if not body.grid.has_tags():
		return cells.size() * yields[0]
	var materials := body.grid.materials
	var total := 0.0
	for idx in cells:
		total += yields[materials[idx]]
	return total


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


## What the parts bin pays for the body: its parts, once they are cut free. The rest is metal for
## the crucible.
static func salvage_value(body: VoxelBody) -> float:
	if not is_salvaged(body):
		return 0.0
	var total := 0.0
	for condition in parts(body):
		total += condition.price()
	return total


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


## Slag per voxel for each material slot of the body (slot 0: its own metal).
static func _slag_yields(body: VoxelBody) -> PackedFloat32Array:
	var share := pow(body.voxel_size / YIELD_VOXEL_SIZE, 3.0)
	var out := PackedFloat32Array([STEEL_YIELD * share])
	if body.tags == null:
		return out
	for slot in range(1, body.tags.materials.size()):
		var material := body.tags.materials[slot] as ScrapMaterial
		out.append((material.slag_yield if material != null else STEEL_YIELD) * share)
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
