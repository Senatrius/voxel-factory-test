extends TestCase
## The game's own yard (the other tests use tests/levels/test_yard.tscn): everything stands where
## it can be used, power reaches it, nothing starts inside anything else, nobody gets out, and
## the drone finds its way from the shed.

const YARD := "res://levels/yard/yard.tscn"
## The ground inside the walls and cliffs.
const INSIDE := Rect2(-24, -24, 53, 47)
## The junk field beyond the north gate.
const FIELD := Rect2(-34, -88, 76, 54)
const TICKETS := 8

var player: Player


func run() -> void:
	var before := Time.get_ticks_msec()
	level = load(YARD).instantiate()
	add_child(level)
	await frames(2)
	note("the yard is ready after %d ms" % (Time.get_ticks_msec() - before))
	var starts: Array[Array] = []
	for body in bodies():
		starts.append([body, body.global_position])
	await frames(180)
	for heap: ScrapHeap in get_tree().get_nodes_in_group(ScrapHeap.GROUP):
		while not heap.is_stocked():
			await frames(1)
	await frames(10)
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	_check_settled(starts)
	await _check_heaps()
	await _check_power()
	_check_tickets()
	await _check_gate()
	_check_fence()
	await _check_reach()
	await _check_drone()


func _check_settled(starts: Array[Array]) -> void:
	var moved := PackedStringArray()
	for start in starts:
		# Contents far from the player were put away as records.
		if not is_instance_valid(start[0]) or not (start[0] as Node).is_inside_tree():
			continue
		var distance: float = (start[0] as VoxelBody).global_position.distance_to(start[1])
		if distance > 0.35:
			moved.append("%s %.2f m" % [start[0].name, distance])
	check(moved.is_empty(), "nothing is pushed out of where it was put %s" % moved)
	var out := PackedStringArray()
	for body in bodies():
		var at := body.global_transform * body.center_of_mass
		var flat := Vector2(at.x, at.z)
		if at.y < -0.05 or not (INSIDE.grow(3.0).has_point(flat) or FIELD.has_point(flat)):
			out.append("%s %s" % [body.name, at])
	check(out.is_empty(), "and everything is inside the walls, above the ground %s" % out)
	check(player.is_on_floor(), "the player stands on the ground")


## The heaps start asleep where they once settled, are real junk, and come down when dug into.
func _check_heaps() -> void:
	for heap: ScrapHeap in get_tree().get_nodes_in_group(ScrapHeap.GROUP):
		check(heap.is_stocked() and heap.get_items().size() == heap.layout.presets.size(),
				"%s has its %d pieces" % [heap.name, heap.layout.presets.size()])
		var worst := 0.0
		var awake := 0
		var items := heap.get_items()
		for i in items.size():
			var moved := items[i].global_position.distance_to(heap.global_transform * heap.layout.places[i].origin)
			worst = maxf(worst, moved)
			awake += int(not items[i].sleeping)
			if moved > 0.1:
				note("%s: %s moved %.2f m" % [heap.name, items[i].name, moved])
		check(worst < 0.1 and awake == 0, "%s lies as it settled, asleep (%d awake, moved %.3f m)" % [heap.name, awake, worst])
	var heap := get_tree().get_first_node_in_group(ScrapHeap.GROUP) as ScrapHeap
	var items := heap.get_items()
	# The piece with the most lying on it.
	var bottom: VoxelBody = null
	var most := 0
	for item in items:
		var on_it := items.filter(func(other: VoxelBody) -> bool:
			var offset := other.global_transform * other.center_of_mass - item.global_transform * item.center_of_mass
			return offset.y > 0.25 and Vector2(offset.x, offset.z).length() < 0.35).size()
		if on_it > most:
			most = on_it
			bottom = item
	var before := items.map(func(item: VoxelBody) -> Vector3: return item.global_position)
	var melted := bottom.apply_heat_sphere(bottom.global_transform * bottom.center_of_mass, 5.0, 100.0)
	check(not melted.is_empty(), "a piece deep in the heap can be melted (%s)" % bottom.preset.display_name if is_instance_valid(bottom) else "a piece deep in the heap can be melted")
	await frames(180)
	var fell := 0
	for i in items.size():
		if is_instance_valid(items[i]) and items[i].global_position.distance_to(before[i]) > 0.05:
			fell += 1
	check(fell >= 1, "and what lay on it comes down (%d moved)" % fell)
	var count := heap.get_items().size()
	player.global_position = Vector3(10, 0.05, 12)
	heap._timer = 0.0
	heap.target_count = count + 1
	await frames(120)
	check(heap.get_items().size() == count + 1, "new junk drops on it while the player is away")


func _check_power() -> void:
	for lever: PowerSwitch in level.find_children("*", "PowerSwitch", true, false):
		lever.on = true
	await frames(30)
	var dark := PackedStringArray()
	for device: PowerDevice in level.find_children("*", "PowerDevice", true, false):
		if not device.powered:
			dark.append(device.get_parent().name)
	check(dark.is_empty(), "power reaches everything with the switch on %s" % dark)


func _check_tickets() -> void:
	var found := {}
	for body in bodies():
		var ticket := body.get_node_or_null("Collectible") as TicketCollectible
		if ticket != null:
			found[ticket.blueprint] = body
			if not ContainerContents.is_attached(body):
				check(body.global_position.y > 5.9, "the loose %s ticket lies on the lookout" % ticket.blueprint.display_name)
	check(found.size() == TICKETS, "%d tickets are hidden here (%d)" % [TICKETS, found.size()])


## The gate to the field is shut, opens with the interact action, and then there is a way through.
func _check_gate() -> void:
	var gate := level.find_child("GateNorth", true, false) as SwingGate
	var through := func() -> bool:
		for x: float in [3.0, 4.0, 5.0]:
			var clear := true
			for step in 20:
				clear = clear and not player.test_move(Transform3D(Basis.IDENTITY, Vector3(x, 0.1, -21.0 - step * 0.5)), Vector3(0, 0, -0.5))
			if clear:
				return true
		return false
	check(not through.call(), "the north gate is shut")
	var handle := Interactable.find(gate.left, gate.left.global_position)
	check(handle != null, "a leaf can be used")
	handle.interact(player)
	await frames(roundi((gate.open_time + 0.2) * Engine.physics_ticks_per_second))
	check(through.call(), "and once open there is a way through to the junk field")
	check(Interactable.find(gate.left, gate.left.global_position) == null, "an open gate offers nothing more")
	var state := gate.save_state(null)
	gate.load_state({}, null)
	await frames(3)
	check(is_zero_approx(gate.left.rotation.y), "a save made before it was opened loads shut")
	gate.load_state(state, null)
	await frames(3)
	check(gate.left.rotation.y > 1.4 and gate.right.rotation.y < -1.4, "one made after loads open")


## Walks the player's shape outwards all along the edge: it always meets something.
func _check_fence() -> void:
	var gaps := PackedStringArray()
	var spots: Array[Array] = []
	for x in range(-22, 29):
		spots.append([Vector3(x, 0.1, 22.0), Vector3(0, 0, 8)])
		if absf(x - 4.0) > 7.5:
			spots.append([Vector3(x, 0.1, -18.5), Vector3(0, 0, -14)])
	# The field: north, west, east, and back towards the yard beside the cutting.
	for x in range(-26, 35):
		spots.append([Vector3(x, 0.1, -76.0), Vector3(0, 0, -20)])
		if absf(x - 4.0) > 9.0:
			spots.append([Vector3(x, 0.1, -42.0), Vector3(0, 0, 14)])
	for z in range(-80, -37):
		spots.append([Vector3(-20.0, 0.1, z), Vector3(-20, 0, 0)])
		spots.append([Vector3(30.0, 0.1, z), Vector3(18, 0, 0)])
	for z in range(-18, 22):
		spots.append([Vector3(27.5, 0.1, z), Vector3(8, 0, 0)])
		spots.append([Vector3(-15.0, 0.1, z), Vector3(-18, 0, 0)])
	for spot in spots:
		for up: float in [0.0, 4.0]:
			# In short steps, as walking would.
			var stopped := false
			for step in 40:
				var from: Vector3 = spot[0] + Vector3.UP * up + spot[1] * (step / 40.0)
				if player.test_move(Transform3D(Basis.IDENTITY, from), spot[1] / 40.0):
					stopped = true
					break
			if not stopped:
				gaps.append(str(spot[0] + Vector3.UP * up))
	check(gaps.is_empty(), "there is no way out %s" % gaps)


## Room to stand in front of every screen.
func _check_reach() -> void:
	for screen: WorldScreen in level.find_children("*", "WorldScreen", true, false):
		await stand_at_screen(player, screen, 0.75)
		await frames(20)
		var off := player.global_position - screen.global_position
		off.y = 0.0
		var aside := (off - screen.global_basis.z * off.dot(screen.global_basis.z)).length()
		check(aside < 0.12 and off.length() < 1.1, "there is room at %s (%.2f m off centre)" % [screen.get_parent().get_parent().name, aside])


func _check_drone() -> void:
	player.global_position = Vector3(2.0, 0.05, 12.0)
	var crucible := level.find_child("Crucible", true, false) as Crucible
	var fabricator := get_fabricator()
	var blueprint := load("res://data/blueprints/hauler_drone.tres") as Blueprint
	var drone := (blueprint.deploys as PackedScene).instantiate() as HaulerDrone
	level.add_child(drone)
	drone.global_position = fabricator.global_position
	drone.activate(blueprint)
	var delivered := [0]
	drone.delivered.connect(func(_body: VoxelBody) -> void: delivered[0] += 1)
	var melted := crucible.total_melted_kg
	for i in 60 * 90:
		await frames(1)
		if delivered[0] >= 2:
			break
	check(delivered[0] >= 2, "a drone made in the shed gets out and hauls scrap into the crucible (%d)" % delivered[0])
	await frames(240)
	check(crucible.total_melted_kg > melted, "where it melts")
