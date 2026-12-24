extends TestCase
## Slag: the currency (add, spend, format), from metal voxels only, the HUD counter
## that runs up to it and fades after the HUD counter time, and that setting.


func run() -> void:
	await load_level()
	_currency()
	_settings()
	await _units()
	await _counter()


func _currency() -> void:
	var start := Slag.amount
	var total := Slag.total_collected
	Slag.add(25)
	Slag.add(0)
	Slag.add(-4)
	check(Slag.amount == start + 25 and Slag.total_collected == total + 25, "add counts, ignores none or negative")
	check(not Slag.spend(start + 26), "can't spend more than there is")
	check(Slag.spend(10) and Slag.amount == start + 15, "spend takes it away")
	check(Slag.total_collected == total + 25, "spending doesn't lower the total collected")
	Slag.add(0.02)
	check(is_equal_approx(Slag.amount, start + 15.02), "fractions count")
	check(Slag.format_amount(3.14159) == "3.14" and Slag.format_amount(214.68) == "214.6" and Slag.format_amount(1280.9) == "1 280",
			"amounts are rounded down, with fewer decimals the more there is")
	var before := Slag.save_state()
	Slag.load_state({"amount": 1000, "total_collected": 2000})
	check(is_equal_approx(Slag.amount, 20.0), "whole units from an old save are worth what a voxel gives now")
	Slag.load_state(before)
	check(Slag.format(12480) == "12 480" and Slag.format(7) == "7" and Slag.format(1000000) == "1 000 000",
			"format spaces thousands")


func _settings() -> void:
	var key := GameSettings.HUD_COUNTER_SECONDS
	var old: float = GameSettings.get_value(key)
	check(is_equal_approx(GameSettings.DEFAULTS[key], 2.5), "HUD counter time defaults to 2.5 s")
	GameSettings.set_value(key, 999.0, false)
	check(is_equal_approx(GameSettings.get_hud_counter_seconds(), 30.0), "the setting is clamped to its limit")
	GameSettings.set_value(key, old, false)


func _units() -> void:
	var ac := spawn("res://data/props/ac_unit.tres", Vector3(-6, 0.02, -2))
	await frames(2)
	var expected := 0.0
	var metal := 0
	var other := 0
	var all := PackedInt32Array()
	for i in ac.grid.cells.size():
		if ac.grid.cells[i] == VoxelGrid.EMPTY:
			continue
		all.append(i)
		# Slot 0 is the body's own material (the casing): metal, like any unnamed material.
		var slot: int = ac.grid.materials[i]
		var material := ac.tags.materials[slot] as ScrapMaterial if slot > 0 else null
		expected += material.slag_yield if material != null else Appraisal.STEEL_YIELD
		if material == null or material.slag_yield > 0.0:
			metal += 1
		else:
			other += 1
	note("AC unit: %d metal voxels, %d other" % [metal, other])
	check(other > 0, "AC unit has voxels that aren't metal")
	check(absf(Appraisal.slag_from(ac, all) - expected) < 0.01, "each voxel gives its material's slag (%.1f)" % expected)
	var small := spawn("res://data/props/pc_case.tres", Vector3(-8, 0.02, -2))
	check(Appraisal.slag_in(small) < small.solid_count * 0.05 / 8.0, "1 cm voxels give an eighth of 2 cm ones")


func _counter() -> void:
	var counter := level.find_child("SlagCounter", true, false) as SlagCounter
	check(counter != null, "the HUD has a slag counter")
	if counter == null:
		return
	var key := GameSettings.HUD_COUNTER_SECONDS
	var old: float = GameSettings.get_value(key)
	GameSettings.set_value(key, 0.5, false)
	await frames(2)
	var start := counter.get_shown()
	Slag.add(300)
	var last := start
	var steps_ok := true
	var reached_at := -1
	for frame in 90:
		await frames(1)
		var shown := counter.get_shown()
		if not is_equal_approx(shown, Slag.amount) and shown <= last:
			steps_ok = false
		last = shown
		if is_equal_approx(shown, Slag.amount) and reached_at < 0:
			reached_at = frame
			check(counter.modulate.a > 0.99, "the counter is up while it counts")
	note("counted 300 units in %d frames" % reached_at)
	check(steps_ok, "the shown number goes up every frame until it catches up")
	check(reached_at > 5 and reached_at < 50, "it counts up over a few frames, not at once nor slowly")
	for frame in 60:
		await frames(1)
	check(counter.modulate.a == 0.0, "it fades once the HUD counter time has passed")
	GameSettings.set_value(key, old, false)
