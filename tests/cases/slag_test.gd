extends TestCase
## Slag: the currency (add, spend, format), one unit per metal voxel only, the HUD counter
## that ticks up through every unit and fades after the HUD counter time, and that setting.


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
	check(Slag.amount == start + 25 and Slag.total_collected == total + 25, "add counts whole units, ignores none or negative")
	check(not Slag.spend(start + 26), "can't spend more than there is")
	check(Slag.spend(10) and Slag.amount == start + 15, "spend takes it away")
	check(Slag.total_collected == total + 25, "spending doesn't lower the total collected")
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
		if material == null or material.value_multiplier > 0.0:
			metal += 1
		else:
			other += 1
	note("AC unit: %d metal voxels, %d other" % [metal, other])
	check(other > 0, "AC unit has voxels that aren't metal")
	check(Appraisal.slag_units(ac, all) == metal, "slag is one unit per metal voxel, none for the rest")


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
		if shown != Slag.amount and shown <= last:
			steps_ok = false
		last = shown
		if shown == Slag.amount and reached_at < 0:
			reached_at = frame
			check(counter.modulate.a > 0.99, "the counter is up while it counts")
	note("counted 300 units in %d frames" % reached_at)
	check(steps_ok, "the shown number goes up every frame until it catches up")
	check(reached_at > 5 and reached_at < 50, "it counts up over a few frames, not at once nor slowly")
	for frame in 60:
		await frames(1)
	check(counter.modulate.a == 0.0, "it fades once the HUD counter time has passed")
	GameSettings.set_value(key, old, false)
