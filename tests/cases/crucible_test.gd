extends TestCase
## Drops a thin panel and a solid steel block into the crucible: both melt within their time
## limits, the pool pays for them, and a tick stays cheap. A piece taken away while it waits
## for its turn in the pool is skipped (the runner fails the test on the error it used to log).


func run() -> void:
	await load_level()
	var crucible := level.get_node("Crucible") as Crucible
	await gone_while_queued(crucible)
	# Let what is left of that melt away, so only the pieces below count.
	for frame in 30 * 60:
		if crucible.get_piece_count() == 0:
			break
		await frames(1)
	await frames(40)
	var top := crucible.global_position + Vector3(0, 1.2, 0)
	var plate := spawn("res://data/props/steel_plate.tres", top + Vector3(-0.1, 0.3, 0), 0.5)
	var block := spawn("res://data/props/steel_block.tres", top)
	await frames(2)
	var voxels := plate.solid_count + block.solid_count
	var expected := Appraisal.slag_in(plate) + Appraisal.slag_in(block)
	var money := Wallet.money
	var slag := Slag.amount
	var crucible_slag := crucible.total_slag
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
	check(Wallet.money == money, "melting pays no money")
	note("slag %.2f for %d voxels" % [Slag.amount - slag, voxels])
	check(absf(Slag.amount - slag - expected) < 0.05 and is_equal_approx(expected, voxels * Appraisal.STEEL_YIELD),
			"it gives all the slag that was in them")
	check(absf(crucible.total_slag - crucible_slag - expected) < 0.05, "the crucible counts the slag it made")


## True while any body of that name (or a piece of it) is left near the crucible.
func _exists(display_name: String) -> bool:
	for body in bodies():
		if body.get_display_name() == display_name and body.global_position.distance_to(level.get_node("Crucible").global_position) < 2.0:
			return true
	return false


## Two plates in the pool; one disappears (sold, melted away, cut to nothing) while its chunks
## wait in the work queue. The other keeps melting.
func gone_while_queued(crucible: Crucible) -> void:
	var top := crucible.global_position + Vector3(0, 1.0, 0)
	var keep := spawn("res://data/props/steel_plate.tres", top + Vector3(-0.15, 0, 0), 0.5)
	var gone := spawn("res://data/props/steel_plate.tres", top + Vector3(0.15, 0.2, 0), 0.5)
	# One chunk per tick, so a round of heating spans frames; free the plate while one of its
	# chunks waits in the queue (white box: reads the crucible's queue).
	var per_tick := crucible.chunks_per_tick
	crucible.chunks_per_tick = 1
	var id := gone.get_instance_id()
	var queued := false
	for i in 300:
		await frames(1)
		if Array(crucible._work_ids).has(id):
			queued = true
			break
	check(queued, "the plate waits in the pool's queue")
	var count := keep.solid_count
	gone.free()
	var melting := false
	for i in 20 * 60:
		await frames(1)
		if not is_instance_valid(keep) or keep.solid_count < count:
			melting = true
			break
	crucible.chunks_per_tick = per_tick
	check(melting, "the other plate keeps melting")
	for body in bodies():
		if body.global_position.distance_to(crucible.global_position) < 2.0 and not body.freeze:
			body.queue_free()
	await frames(2)

