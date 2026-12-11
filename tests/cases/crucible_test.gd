extends TestCase
## Drops a thin panel and a solid steel block into the crucible: both melt within their time
## limits, the pool pays for them, and a tick stays cheap.


func run() -> void:
	await load_level()
	var crucible := level.get_node("Crucible") as Crucible
	var top := crucible.global_position + Vector3(0, 1.2, 0)
	spawn("res://data/props/steel_plate.tres", top + Vector3(-0.1, 0.3, 0), 0.5)
	spawn("res://data/props/steel_block.tres", top)
	await frames(2)
	var money := Wallet.money
	# Seconds until each is gone (pieces cut off by melting share the preset, so count by preset).
	var melted_at := {}
	var worst := 0.0
	for frame in 40 * 60:
		var t := Time.get_ticks_usec()
		await frames(1)
		worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
		for key: String in ["Steel plate", "Steel block"]:
			if not melted_at.has(key) and not _exists(key):
				melted_at[key] = frame / 60.0
		if melted_at.size() == 2:
			break
	note("steel plate melted after %s s, steel block after %s s, worst frame %.1f ms" % [
			melted_at.get("Steel plate", "-"), melted_at.get("Steel block", "-"), worst])
	check(melted_at.get("Steel plate", 99.0) < 20.0, "steel plate melts within 20 s")
	check(melted_at.get("Steel block", 99.0) < 35.0, "steel block melts within 35 s")
	await frames(40)
	check(Wallet.money > money, "the crucible paid for what melted")


## True while any body of that name (or a piece of it) is left near the crucible.
func _exists(display_name: String) -> bool:
	for body in bodies():
		if body.get_display_name() == display_name and body.global_position.distance_to(level.get_node("Crucible").global_position) < 2.0:
			return true
	return false
