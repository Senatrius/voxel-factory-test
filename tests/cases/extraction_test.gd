extends TestCase
## Salvage end to end: cutting brackets frees intact parts, counts stay consistent across pieces,
## damage lowers prices, loot sits inside containers, the parts bin sells.


## Bodies cut from the same spawn (sharing `tags`) holding the part, as [body, integrity].
func holders(part: VoxelPart, tags: VoxelTags) -> Array:
	var out := []
	for body in bodies():
		if body.tags != tags:
			continue
		var slot := tags.parts.find(part)
		var integrity := body.get_part_integrity(slot)
		if integrity > Appraisal.MIN_LISTED_INTEGRITY:
			out.append([body, integrity])
	return out


func run() -> void:
	await load_level()
	var compressor: VoxelPart = load("res://data/parts/compressor.tres")
	var fan_motor: VoxelPart = load("res://data/parts/fan_motor.tres")
	var drum: VoxelPart = load("res://data/parts/washer_drum.tres")
	var motor: VoxelPart = load("res://data/parts/washer_motor.tres")

	var ac := spawn("res://data/props/ac_unit.tres", Vector3(-5.2, 0.02, -1.8))
	await frames(10)
	var tags := ac.tags
	var feet := []
	for x in [29, 30, 34, 35]:
		for z in range(7, 14):
			feet.append(Vector3i(x, 4, z))
	cut(ac, feet + [Vector3i(31, 19, 9), Vector3i(27, 9, 6)])
	cut(ac, [Vector3i(13, 25, 13), Vector3i(14, 25, 14)], 0.03)
	await frames(90)
	var found := holders(compressor, tags)
	check(found.size() == 1 and found[0][0] != ac, "compressor came out as its own piece")
	if found.size() == 1:
		check(found[0][1] > 0.95, "compressor nearly intact")
		var piece: VoxelBody = found[0][0]
		check(Appraisal.is_salvaged(piece), "freed compressor counts as salvaged")
		note("compressor piece: %d voxels, bin pays %.2f" % [piece.solid_count, Appraisal.salvage_value(piece)])
	var fan := holders(fan_motor, tags)
	check(fan.size() == 1 and fan[0][0] != ac, "fan motor came out with its fan")

	var washer := spawn("res://data/props/washing_machine.tres", Vector3(-5.3, 0.02, 1.6))
	await frames(10)
	var shaft := []
	for x in range(13, 18):
		for y in range(17, 22):
			shaft.append(Vector3i(x, y, 1))
	cut(washer, shaft, 0.03)
	var brackets := []
	for x in range(18, 25):
		brackets.append(Vector3i(x, 3, 11))
		brackets.append(Vector3i(x, 3, 17))
	cut(washer, brackets, 0.025)
	await frames(90)
	var d := holders(drum, washer.tags)
	check(d.size() == 1 and d[0][0] != washer and d[0][1] > 0.95, "drum came off its shaft intact")
	var m := holders(motor, washer.tags)
	check(m.size() == 1 and m[0][0] != washer and m[0][1] > 0.95, "motor came off its brackets intact")
	check(inconsistent_bodies() == 0, "voxel, material and part counts consistent in every body")

	if d.size() == 1:
		var drum_body: VoxelBody = d[0][0]
		var before := Appraisal.salvage_value(drum_body)
		var holes := []
		for z in range(5, 27, 2):
			holes.append_array([Vector3i(5, 19, z), Vector3i(24, 19, z), Vector3i(15, 9, z)])
		cut(drum_body, holes, 0.05)
		await frames(30)
		var after := 0.0
		for entry in holders(drum, washer.tags):
			after = maxf(after, Appraisal.salvage_value(entry[0]))
		note("drum %.2f -> %.2f after holes" % [before, after])
		check(after < before, "damage lowers the part price")

	var item: VoxelBody = null
	for i in 12:
		var locker := spawn("res://data/props/locker.tres", Vector3(-9 + i * 0.5, 0.02, 4.5))
		await frames(1)
		for body in bodies():
			if body.preset != null and body.preset.display_name in ["Toolbox", "Old radio", "Cash box"] \
					and body.global_position.distance_to(locker.global_position) < 0.6:
				item = body
		if item != null:
			await frames(60)
			var box := AABB(locker.global_position, locker.get_extent())
			check(box.has_point(item.global_transform * item.center_of_mass), "%s stays inside the locker" % item.get_display_name())
			break
	check(item != null, "a locker had something inside")

	var bin := level.get_node("PartsBin") as PartsBin
	if found.size() == 1:
		var piece: VoxelBody = found[0][0]
		var expected := Wallet.sale_price(Appraisal.salvage_value(piece))
		var money := Wallet.money
		piece.global_position = bin.global_position + Vector3(-0.1, 0.9, -0.1)
		piece.linear_velocity = Vector3.ZERO
		await frames(90)
		check(bin.get_items().has(piece), "the compressor lies in the bin, ready to sell")
		bin.sell_all()
		await frames(2)
		note("bin paid %.2f (expected %.2f)" % [Wallet.money - money, expected])
		check(not is_instance_valid(piece) and Wallet.money - money >= expected * 0.99, "the bin sold the compressor")
