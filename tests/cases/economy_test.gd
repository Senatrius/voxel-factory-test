extends TestCase
## What scrap is worth, without physics: slag by material, part prices, the salvage rule, spawn tables.


func run() -> void:
	await load_level()
	var ac := spawn("res://data/props/ac_unit.tres", Vector3(-6, 0.02, -2))
	await frames(2)
	var copper: ScrapMaterial = load("res://data/materials/copper.tres")
	var copper_slot := ac.tags.materials.find(copper)
	check(copper_slot > 0, "AC unit has copper")
	note("AC unit: %.1f slag" % Appraisal.slag_in(ac))
	check(copper.slag_yield > Appraisal.STEEL_YIELD, "copper gives more slag than steel")
	check(Appraisal.slag_in(ac) > 100.0 and Appraisal.slag_in(ac) < 200.0, "an AC unit's slag is in the expected range")
	check(not Appraisal.is_salvaged(ac) and Appraisal.salvage_value(ac) == 0.0,
			"parts inside a whole unit don't sell as parts")
	var all_cells := PackedInt32Array()
	for i in ac.grid.cells.size():
		if ac.grid.cells[i] != VoxelGrid.EMPTY:
			all_cells.append(i)
	check(absf(Appraisal.slag_from(ac, all_cells) - Appraisal.slag_in(ac)) < 0.01, "slag from every cell is the slag in the body")

	var part: ScrapPart = load("res://data/parts/compressor.tres")
	check(is_equal_approx(part.price_at(1.0), part.value), "intact part sells for its value")
	check(is_equal_approx(part.price_at(0.8), part.value * 0.64), "damage costs the square")
	check(part.price_at(part.min_integrity - 0.01) == 0.0, "below min integrity it is scrap")

	var table: SpawnTable = load("res://data/spawn_tables/safe_contents.tres")
	var counts := {}
	for i in 2000:
		var preset := table.pick()
		counts[preset.display_name] = counts.get(preset.display_name, 0) + 1
	note("safe contents over 2000 rolls: %s" % counts)
	check(counts.get("Cash box", 0) > counts.get("Old radio", 0) * 3, "spawn table follows its weights")
	check(is_equal_approx(Wallet.sale_price(10.0), 10.0 * Upgrades.get_value(UpgradeId.SCRAP_PRICE, 1.0)),
			"sale price applies the scrap price upgrade")
	_upgrades()


## The money upgrades are steps, not leaps: all of a kind bought about doubles or triples it.
func _upgrades() -> void:
	for def in Upgrades.catalog.upgrades:
		var full := def.apply(1.0, def.max_level) if not def.is_share else 0.5 + def.per_level * def.max_level
		note("%s: %s x %d -> %.2f, $%.0f to max" % [def.display_name, def.describe_step(), def.max_level, full, _total_cost(def)])
		check(full <= 3.0 and full >= 0.5 and def.describe_step() != "+0%", "%s stays within bounds" % def.display_name)


func _total_cost(def: UpgradeDef) -> float:
	var total := 0.0
	for level in def.max_level:
		total += def.cost_for_level(level)
	return total
