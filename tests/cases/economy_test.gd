extends TestCase
## Prices without physics: melt value by material, part prices, the salvage rule, spawn tables.


func run() -> void:
	await load_level()
	var ac := spawn("res://data/props/ac_unit.tres", Vector3(-6, 0.02, -2))
	await frames(2)
	var copper: ScrapMaterial = load("res://data/materials/copper.tres")
	var copper_slot := ac.tags.materials.find(copper)
	check(copper_slot > 0, "AC unit has copper")
	check(is_equal_approx(Appraisal.voxel_value(ac, copper_slot), Appraisal.voxel_value(ac) * 4.0),
			"copper voxels are worth 4x")
	var melt := Appraisal.melt_value(ac)
	note("AC unit melts for %.2f, bin pays %.2f" % [melt, Appraisal.bin_value(ac)])
	check(melt > 50.0 and melt < 120.0, "AC unit melt value in the expected range")
	check(not Appraisal.is_salvaged(ac) and Appraisal.salvage_value(ac) == 0.0,
			"parts inside a whole unit don't sell as parts")
	check(is_equal_approx(Appraisal.bin_value(ac), melt * Appraisal.BIN_SCRAP_RATE),
			"the bin pays scrap rate for a whole unit")
	var all_cells := PackedInt32Array()
	for i in ac.grid.cells.size():
		if ac.grid.cells[i] != VoxelGrid.EMPTY:
			all_cells.append(i)
	check(is_equal_approx(Appraisal.cells_value(ac, all_cells), melt), "cells_value of every cell equals melt_value")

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
