extends TestCase
## Blasts on many things at once, what is brittle breaking into chunks, and the charges the
## player throws: grenades, napalm, and the crate they come from.

const PILE := ["car_wreck", "concrete_barrier", "concrete_barrier", "pallet", "oil_drum", "washing_machine",
	"storage_tank", "small_crate", "tyre", "cable_drum", "fridge", "steel_beam"]


func run() -> void:
	level = Node3D.new()
	add_child(level)
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	shape.shape = box
	shape.position.y = -0.5
	ground.add_child(shape)
	level.add_child(ground)
	await _check_chunks()
	await _check_metal()
	await _check_pile()
	await _check_napalm()
	await _check_throwing()


func _spawn(prop: String, at: Vector3) -> VoxelBody:
	return (load("res://data/props/%s.tres" % prop) as VoxelBodyPreset).spawn(level, Transform3D(Basis.IDENTITY, at))


func _clear() -> void:
	for body in bodies():
		body.queue_free()
	await frames(5)


func _check_chunks() -> void:
	var barrier := _spawn("concrete_barrier", Vector3.ZERO)
	await frames(30)
	var before := barrier.solid_count
	Blast.detonate(level, Vector3(0.5, 0.5, 0), load("res://data/blasts/grenade.tres"))
	await frames(150)
	var left := bodies()
	var total := 0
	var wrong := PackedStringArray()
	for body in left:
		total += body.solid_count
		if body.validate() != "":
			wrong.append(body.validate())
	check(left.size() >= 6, "a grenade breaks a concrete barrier into %d chunks" % left.size())
	check(total > before * 0.7 and total < before, "most of the concrete is still there (%d of %d voxels)" % [total, before])
	check(wrong.is_empty(), "and the pieces add up %s" % wrong)
	await _clear()


func _check_metal() -> void:
	var drum := _spawn("oil_drum", Vector3.ZERO)
	await frames(30)
	var before := drum.solid_count
	Blast.detonate(level, Vector3(0.9, 0.4, 0), load("res://data/blasts/grenade.tres"))
	await frames(3)
	check(is_instance_valid(drum) and drum.solid_count < before and drum.solid_count > before / 2,
			"fragments only riddle a steel drum (%d of %d voxels)" % [drum.solid_count, before])
	check(drum.linear_velocity.length() > 1.0, "and it flies (%.1f m/s)" % drum.linear_velocity.length())
	await _clear()


func _check_pile() -> void:
	for i in PILE.size():
		_spawn(PILE[i], Vector3(cos(i * 2.4) * 1.5, 0.6 + 0.35 * i, sin(i * 2.4) * 1.5))
	await frames(240)
	var blast := Blast.detonate(level, Vector3(0, 0.8, 0), load("res://data/blasts/grenade.tres"))
	var steps := 0
	while is_instance_valid(blast) and blast.is_busy() and steps < 60:
		await frames(1)
		steps += 1
	check(steps < 30, "damage to a pile is worked out within %d steps" % steps)
	await frames(120)
	check(not is_instance_valid(blast), "and the blast is gone")
	await _clear()


func _check_napalm() -> void:
	var car := _spawn("car_wreck", Vector3.ZERO)
	await frames(40)
	var before := car.solid_count
	var spill := (load("res://world/hazards/burning_spill.tscn") as PackedScene).instantiate() as BurningSpill
	level.add_child(spill)
	spill.global_position = Vector3(0, 2.2, 0)
	await frames(360)
	check(is_instance_valid(car) and before - car.solid_count > 2000, "napalm eats into a car (%d of %d voxels)" % [before - car.solid_count, before])
	await frames(420)
	check(not is_instance_valid(spill), "it burns out")
	await _clear()
	# Alone under it, so that enough of it lands on the can.
	var can := _spawn("fuel_can", Vector3.ZERO)
	await frames(20)
	var second := (load("res://world/hazards/burning_spill.tscn") as PackedScene).instantiate() as BurningSpill
	level.add_child(second)
	second.global_position = Vector3(0, 1.2, 0)
	await frames(420)
	check(not is_instance_valid(can) or Hazard.find_on(can) == null, "and it sets off a fuel can")
	second.queue_free()
	await _clear()


func _check_throwing() -> void:
	var player := (load("res://player/player.tscn") as PackedScene).instantiate() as Player
	level.add_child(player)
	player.global_position = Vector3(0, 0.05, 6)
	var crate := (load("res://world/supply_crate/supply_crate.tscn") as PackedScene).instantiate() as SupplyCrate
	level.add_child(crate)
	crate.global_position = Vector3(3, 0, 6)
	await frames(10)
	var tool := player.thrower
	check(tool.is_empty() and tool.throw_selected() == null, "empty pockets throw nothing")
	var handle := Interactable.find(crate.get_node("Body"), crate.global_position)
	handle.interact(player)
	check(tool.get_count(tool.kinds[0]) == tool.kinds[0].most_carried and tool.get_count(tool.kinds[1]) == tool.kinds[1].most_carried,
			"the crate fills the pockets with both kinds")
	handle.interact(player)
	check(tool.get_count(tool.kinds[0]) == tool.kinds[0].most_carried, "and no more than fits")
	var grenade := tool.throw_selected()
	check(grenade != null and tool.get_count(tool.kinds[0]) == tool.kinds[0].most_carried - 1, "G throws one")
	check(tool.throw_selected() == null, "not two at once")
	await frames(60)
	check(is_instance_valid(grenade) and grenade.global_position.distance_to(player.global_position) > 4.0, "it lands away from the player")
	var saved := (Hazard.find_on(grenade) as FusedCharge).save_state(null)
	check(saved.armed and saved.left > 0.5 and saved.left < 2.0, "a burning fuse is saved (%.1f s left)" % saved.left)
	await frames(120)
	check(not is_instance_valid(grenade), "and goes off when it has burnt down")
	tool.select_next()
	var napalm := tool.throw_selected()
	await frames(100)
	check(not is_instance_valid(napalm) and level.find_children("*", "BurningSpill", false, false).size() == 1, "napalm bursts where it hits")
	var state := tool.save_state()
	tool.load_state({})
	check(tool.is_empty(), "an old save has empty pockets")
	tool.load_state(state)
	check(tool.get_count(tool.kinds[1]) == tool.kinds[1].most_carried - 1, "a new one keeps them")
