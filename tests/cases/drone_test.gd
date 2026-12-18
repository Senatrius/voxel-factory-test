extends TestCase
## The hauler drone: built at the fabricator and switched on with E (it lifts off the plate);
## one may be active; what it will and won't haul; a haul run where scrap near the crucible
## ends up in it (paid like any melting) while a fuel can is left alone, the carried piece
## collides with nothing and keeps clear of the ground; it gives up on a piece the player grabs;
## removing it mid-carry gives the piece its collision back.

const SCRAP := ["res://data/props/scrap/rod.tres", "res://data/props/scrap/flat_bar.tres",
	"res://data/props/tin_can.tres"]

var player: Player
var fabricator: Fabricator
var crucible: Crucible
var drone: HaulerDrone
var blueprint: Blueprint = load("res://data/blueprints/hauler_drone.tres")


func run() -> void:
	await load_level()
	Slag.spend(Slag.amount)
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	fabricator = get_tree().get_first_node_in_group(Fabricator.GROUP) as Fabricator
	crucible = get_tree().get_first_node_in_group(Crucible.GROUP) as Crucible
	await frames(20)
	await _build_and_activate()
	if drone == null:
		return
	_limit()
	await _choosing()
	await _haul_run()
	await _gives_up_when_grabbed()
	await _freed_mid_carry()
	Slag.spend(Slag.amount)


func _build_and_activate() -> void:
	var model: VoxelModelData = load("res://assets/voxels/props/hauler_drone.vox")
	check(blueprint.get_slag_cost() == model.get_voxel_count(), "the drone costs a slag per voxel (%d)" % blueprint.get_slag_cost())
	check(fabricator.blueprints.has(blueprint), "the fabricator offers it")
	Slag.add(blueprint.get_slag_cost())
	fabricator.seconds_per_voxel = 0.002
	fabricator.select(blueprint)
	check(fabricator.start(), "it can be built")
	for frame in 300:
		if fabricator.state == Fabricator.State.DONE:
			break
		await frames(1)
	player.global_position = fabricator.global_position + fabricator.global_basis.z * 0.75 - Vector3(0, fabricator.global_position.y - 0.05, 0)
	player.rotation = Vector3.ZERO
	await frames(2)
	player.head.look_at(fabricator.get_item_center())
	await frames(3)
	check(player.interact.get_prompt().contains("Activate Hauler drone"), "E offers to activate it")
	await tap(InputActions.INTERACT)
	await frames(2)
	drone = fabricator.get_last_deployed() as HaulerDrone
	check(drone != null and drone.is_in_group(HaulerDrone.GROUP), "pressing E switches on a drone")
	if drone == null:
		return
	check(fabricator.state == Fabricator.State.IDLE, "and clears the plate")
	var start_y := fabricator.global_position.y
	var flat := Vector2(drone.global_position.x - fabricator.global_position.x, drone.global_position.z - fabricator.global_position.z)
	check(flat.length() < 0.01 and absf(drone.global_position.y - start_y) < 0.05, "it starts where it was printed")
	await frames(90)
	check(drone.global_position.y > start_y + 0.7, "it lifts off the table")


func _limit() -> void:
	check(blueprint.get_active_count() == 1 and blueprint.get_unavailable_reason() == "1 / 1 active",
			"one drone is active, the limit")
	fabricator.select(blueprint)
	check(not fabricator.start() and fabricator.get_status().begins_with("Limit reached"),
			"another can't be built while it is")
	fabricator.select(null)


## What it picks: metal junk; not hazards, cash, containers, seated or held things, hot pieces,
## freed parts, or what is too heavy.
func _choosing() -> void:
	var spot := Vector3(-8.0, 0.05, -16.0)
	var rod := spawn(SCRAP[0], spot)
	var fuel := spawn("res://data/props/fuel_can.tres", spot + Vector3(1, 0, 0))
	var cash := spawn("res://data/props/cash_wad.tres", spot + Vector3(2, 0, 0))
	var chest := spawn("res://data/props/chest.tres", spot + Vector3(3, 0, 0))
	var safe := spawn("res://data/props/old_safe.tres", spot + Vector3(0, 0, 2))
	var hot := spawn(SCRAP[1], spot + Vector3(1, 0, 2))
	var ac := spawn("res://data/props/ac_unit.tres", spot + Vector3(3, 0, 3))
	await frames(60)
	check(drone.is_haulable(rod), "a scrap rod is haulable")
	check(not drone.is_haulable(fuel), "a fuel can (hazard) isn't")
	check(not drone.is_haulable(cash), "cash isn't")
	check(not drone.is_haulable(chest), "a chest (container) isn't")
	var chest_contents := chest.get_node("Contents") as ContainerContents
	var seated := chest_contents.get_items() if chest_contents != null and chest_contents.has_method("get_items") else []
	if not seated.is_empty():
		check(not drone.is_haulable(seated[0] as VoxelBody), "what is seated in a chest isn't")
	check(not drone.is_haulable(safe), "a safe (%d kg) is too heavy" % safe.mass)
	hot.apply_heat_sphere(hot.global_position + hot.get_extent() * 0.5, 0.03, 0.5)
	check(not drone.is_haulable(hot), "a piece still hot from the torch isn't")
	rod.hand_driven = true
	check(not drone.is_haulable(rod), "nor one the player holds")
	rod.hand_driven = false
	var compressor: VoxelPart = load("res://data/parts/compressor.tres")
	var slot := ac.tags.parts.find(compressor)
	var cells := PackedInt32Array()
	for i in ac.grid.cells.size():
		if ac.grid.cells[i] != VoxelGrid.EMPTY and ac.grid.parts[i] == slot:
			cells.append(i)
	var part := ac.split_off(cells)
	await frames(30)
	check(part != null and Appraisal.is_salvaged(part) and not drone.is_haulable(part),
			"a freed compressor isn't: it's worth more as a part")
	for body: VoxelBody in [rod, fuel, cash, chest, safe, hot, ac, part]:
		if is_instance_valid(body):
			body.queue_free()
	await frames(10)


## Scrap around the crucible goes in; a fuel can stays put. Watches the carried piece.
func _haul_run() -> void:
	drone.search_radius = 4.5
	var spots := [Vector3(4.4, 0.05, 0.0), Vector3(0.4, 0.05, 2.6), Vector3(2.4, 0.05, -0.6)]
	var pieces: Array[VoxelBody] = []
	for i in SCRAP.size():
		pieces.append(spawn(SCRAP[i], spots[i]))
	var fuel := spawn("res://data/props/fuel_can.tres", Vector3(1.0, 0.05, 0.0))
	var locked: Array[VoxelBody] = []
	var released_ok := [true]
	drone.locked_on.connect(func(b: VoxelBody) -> void: locked.append(b))
	drone.delivered.connect(func(b: VoxelBody) -> void:
		released_ok[0] = released_ok[0] and b.collision_layer & PhysicsLayers.WORLD != 0 and b.gravity_scale > 0.0)
	var money := Wallet.money
	var slag := Slag.amount
	var carried_layers_off := true
	var lowest_clearance := INF
	var lowest_at := ""
	var in_crucible := {}
	for frame in 90 * 60:
		await frames(1)
		var target := drone.get_target()
		# Cruising: a second after lifting a piece off the floor, it has climbed to height.
		if drone.state == HaulerDrone.State.CARRYING and target != null and drone.get_state_time() > 1.0:
			carried_layers_off = carried_layers_off and target.collision_layer == 0 and target.collision_mask == 0
			var box := target.global_transform * AABB(Vector3.ZERO, target.get_extent())
			var below := _ground_below(Vector3(box.get_center().x, box.position.y, box.get_center().z), target)
			if box.position.y - below < lowest_clearance:
				lowest_clearance = box.position.y - below
				lowest_at = "t %.2f s, speed %.2f, drone y %.2f, piece %s at %s, ground %.2f" % [drone.get_state_time(),
						Vector2(drone.velocity.x, drone.velocity.z).length(), drone.global_position.y, target.preset.display_name,
						box.position.snapped(Vector3.ONE * 0.01), below]
		for piece in pieces:
			if not is_instance_valid(piece) or piece.solid_count == 0 or crucible.melt_zone.overlaps_body(piece):
				in_crucible[piece] = true
		if in_crucible.size() == pieces.size():
			break
	note("%d of %d pieces in the crucible, lowest carried clearance %.2f m, delivered %d" % [
			in_crucible.size(), pieces.size(), lowest_clearance, drone.get_delivered_count()])
	note("lowest: " + lowest_at)
	check(in_crucible.size() == pieces.size(), "the drone takes every scrap piece to the crucible")
	check(not locked.has(fuel) and is_instance_valid(fuel) and not crucible.melt_zone.overlaps_body(fuel),
			"it leaves the fuel can alone")
	check(carried_layers_off, "a carried piece collides with nothing")
	check(released_ok[0], "and gets its collision and gravity back when let go")
	check(lowest_clearance > 1.0, "carried pieces stay well clear of the ground and what is on it")
	for frame in 20 * 60:
		if Wallet.money > money and Slag.amount > slag:
			break
		await frames(1)
	check(Wallet.money > money and Slag.amount > slag, "the crucible pays for them like for anything dropped in")
	fuel.queue_free()
	await frames(5)


## The player takes the piece the drone is going for: it gives up and goes back to waiting.
func _gives_up_when_grabbed() -> void:
	var rod := spawn(SCRAP[0], Vector3(4.4, 0.05, 0.0))
	for frame in 10 * 60:
		await frames(1)
		if drone.get_target() == rod:
			break
	check(drone.get_target() == rod and drone.state == HaulerDrone.State.APPROACH, "it goes for a new rod")
	rod.hand_driven = true
	await frames(3)
	check(drone.get_target() == null and drone.state == HaulerDrone.State.IDLE, "and gives up when the player holds it")
	rod.hand_driven = false
	rod.queue_free()
	await frames(5)


## Removed while carrying (the level unloads, say): the piece gets its collision back.
func _freed_mid_carry() -> void:
	var can := spawn(SCRAP[2], Vector3(4.4, 0.05, 0.0))
	for frame in 15 * 60:
		await frames(1)
		if drone.state == HaulerDrone.State.CARRYING:
			break
	check(drone.state == HaulerDrone.State.CARRYING and drone.get_target() == can, "it carries the can off")
	drone.queue_free()
	await frames(2)
	check(is_instance_valid(can) and can.collision_layer & PhysicsLayers.WORLD != 0 and can.gravity_scale > 0.0,
			"removed mid-carry, the can gets its collision back")
	await frames(120)
	check(not drone_exists() and can.global_position.y < 1.0, "and falls")
	check(blueprint.get_active_count() == 0 and blueprint.is_available(), "with no drone, another can be built")


func drone_exists() -> bool:
	return get_tree().get_node_count_in_group(HaulerDrone.GROUP) > 0


func _ground_below(point: Vector3, ignore: CollisionObject3D) -> float:
	var query := PhysicsRayQueryParameters3D.create(point, point - Vector3(0, 10, 0), PhysicsLayers.WORLD, [ignore.get_rid()])
	var hit := get_viewport().get_world_3d().direct_space_state.intersect_ray(query)
	return hit.position.y if not hit.is_empty() else 0.0
