extends TestCase
## Containers and what is inside them (ContainerContents), and shut doors merged into loose
## cabinets (HingedDoor). Things spawn seated in slots as each container's layout sets them out
## (rows at the back of a fridge, lanes from the front of a vending machine, scattered in a
## chest), never overlapping and standing on a surface. A vending machine full of cans that
## tips over comes to rest like an empty one; what is inside rides along while it is shut.
## Things dropped in glide into a free slot; what fits nowhere rests where it lies, held. E
## takes a thing out (what is in its way first) and tosses it to the player. Grabbing, cutting
## next to or editing an item lets it go; an open container tipped past 35 degrees spills, a
## shut one keeps everything, and spills when opened upside down. Far from the player a
## container keeps what is in its slots as records (no bodies), makes them again where they
## were when the player comes near or the container is cut, and keeps damaged things as bodies.

const VENDING := "res://data/props/vending_machine.tres"
const FRIDGE := "res://data/props/fridge.tres"
const CHEST := "res://data/props/chest.tres"
const LOCKER := "res://data/props/locker.tres"
const CAN := "res://data/props/tin_can.tres"
const RADIO := "res://data/props/radio.tres"

var player: Player


## Spawns a container at `at`, after clearing loose things left there by earlier checks.
## `full`: its table never rolls empty.
func spawn_clear(path: String, at: Vector3, full := false, yaw := 0.0) -> VoxelBody:
	for body in bodies():
		if not body.freeze or ContainerContents.is_attached(body):
			if body.global_position.distance_to(at) < 2.5:
				body.queue_free()
	await frames(2)
	var contents := _contents_feature(path)
	var table := contents.table
	if full:
		contents.table = table.duplicate()
		contents.table.empty_chance = 0.0
	var body := spawn(path, at, yaw)
	contents.table = table
	return body


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	_park_player()
	await layouts()
	await toppled(VENDING, Vector3(12.0, 0.02, -12.0), 260.0)
	await toppled(FRIDGE, Vector3(8.0, 0.02, -12.0), 90.0)
	await drop_in()
	await fill_up()
	await take_out()
	await take_blocked()
	await releases()
	await tilt()
	await opened_upside_down()
	await records()


## Each container's contents as its layout sets them out: seated in slots, on a surface,
## inside, not overlapping.
func layouts() -> void:
	var fridge := await spawn_clear(FRIDGE, Vector3(4.0, 0.02, -12.0), true)
	var vending := await spawn_clear(VENDING, Vector3(8.0, 0.02, -12.0), true)
	var chest := await spawn_clear(CHEST, Vector3(12.0, 0.02, -12.0), true)
	await frames(5)
	for container: VoxelBody in [fridge, vending, chest]:
		var holder := container.get_node("Contents") as ContainerContents
		var items := holder.get_items()
		var vs := container.voxel_size
		var levels: Array[int] = []
		for surface in holder.get_surfaces():
			levels.append(surface.level)
		var boxes: Array[AABB] = []
		var placed := 0
		for item in items:
			var box := _box(container, item)
			boxes.append(box)
			var on_level := levels.any(func(l: int) -> bool: return absf(box.position.y - l * vs) < 0.001)
			var inside := AABB(Vector3.ZERO, container.get_extent()).grow(0.001).encloses(box)
			if holder.is_in_slot(item) and on_level and inside:
				placed += 1
		var overlaps := 0
		for i in boxes.size():
			for j in range(i + 1, boxes.size()):
				if boxes[i].grow(-0.001).intersects(boxes[j]):
					overlaps += 1
		check(items.size() > 0 and placed == items.size() and overlaps == 0,
				"%s: %d things, all in slots on a surface inside it, %d overlapping" % [container.get_display_name(), items.size(), overlaps])
	# Fridge rows: everything against the back (liner at z 4, so z 5).
	var fridge_items := (fridge.get_node("Contents") as ContainerContents).get_items()
	var at_back := fridge_items.filter(func(item: VoxelBody) -> bool: return absf(_box(fridge, item).position.z - 5 * fridge.voxel_size) < 0.001).size()
	check(at_back == fridge_items.size(), "fridge: in rows against the back (%d of %d)" % [at_back, fridge_items.size()])
	# Vending lanes: centred on a lane, the front-most spot of each lane taken first.
	var holder := vending.get_node("Contents") as ContainerContents
	var centred := 0
	var lanes_front: Dictionary[int, float] = {}
	for item in holder.get_items():
		var box := _box(vending, item)
		var centre := box.get_center() / vending.voxel_size
		for lane in holder.lanes:
			# A footprint an even number of voxels wide centres on a voxel's edge.
			if absf(centre.x - (lane + 0.5)) <= 0.51:
				centred += 1
				var key := lane * 1000 + roundi(box.position.y / vending.voxel_size)
				lanes_front[key] = maxf(lanes_front.get(key, 0.0), box.end.z)
	# All as far forward as the tray allows (a voxel over its edge at most).
	var front_most: float = lanes_front.values().max()
	var fronts := lanes_front.values().filter(func(z: float) -> bool: return absf(z - front_most) < 0.001).size()
	check(centred == holder.get_items().size() and fronts == lanes_front.size() and front_most > 33 * vending.voxel_size,
			"vending machine: %d of %d centred in lanes, %d of %d lanes stocked from the front" % [centred, holder.get_items().size(), fronts, lanes_front.size()])
	# Chest: scattered at all angles.
	var askew := (chest.get_node("Contents") as ContainerContents).get_items().filter(
			func(item: VoxelBody) -> bool: return absf(item.global_basis.x.dot(chest.global_basis.x)) < 0.99).size()
	check(askew > 0, "chest: things lie at random angles (%d askew)" % askew)
	for container: VoxelBody in [fridge, vending, chest]:
		container.queue_free()
	await frames(2)


## Tips a full container over backwards; it must come to rest within a few seconds and stay.
func toppled(path: String, at: Vector3, shove: float) -> void:
	var body := await spawn_clear(path, at, true)
	await frames(20)
	var holder := body.get_node("Contents") as ContainerContents
	var hinge := body.get_node("Hinge") as HingedDoor
	var items := holder.get_items()
	check(hinge.is_merged() and items.size() > 0,
			"%s: door part of its body, %d things inside seated" % [body.get_display_name(), items.size()])
	body.apply_impulse(Vector3(0.0, 0.0, -shove), body.global_transform * Vector3(body.get_extent().x * 0.5, body.get_extent().y * 0.95, 0.0) - body.global_position)
	var rest_at := -1.0
	for i in 8 * 60:
		await frames(1)
		var moving := not body.sleeping and (body.linear_velocity.length() > 0.02 or body.angular_velocity.length() > 0.05)
		if moving:
			rest_at = -1.0
		elif rest_at < 0.0:
			rest_at = i / 60.0
	var tipped := body.global_basis.y.y < 0.5
	var spot := body.global_position
	await frames(120)
	var creep := body.global_position.distance_to(spot)
	note("%s tipped %s, at rest from %.1f s, then moved %.3f m in 2 s" % [body.get_display_name(), tipped, rest_at, creep])
	check(tipped and rest_at >= 0.0 and rest_at < 5.0 and creep < 0.01,
			"%s tipped over full comes to rest and stays put" % body.get_display_name())
	check(items.all(func(item: VoxelBody) -> bool: return is_instance_valid(item) and ContainerContents.is_attached(item)),
			"and what is inside stayed seated (it is shut)")
	body.queue_free()
	await frames(2)


## A can dropped askew into an open chest glides into a slot, standing square on the floor (and
## square to the chest); a
## second dropped onto it goes into a free slot beside it.
func drop_in() -> void:
	var chest := await _open_empty_chest()
	var holder := chest.get_node("Contents") as ContainerContents
	var floor_y := holder.get_surfaces()[0].level * chest.voxel_size
	var inner := chest.global_transform * Vector3(chest.get_extent().x * 0.5, 0.25, chest.get_extent().z * 0.5)
	var can := spawn(CAN, inner)
	can.global_basis = Basis(Vector3.RIGHT, deg_to_rad(20.0)) * Basis(Vector3.UP, 0.4)
	var seated_at := -1.0
	for i in 120:
		await frames(1)
		if holder.is_in_slot(can) and seated_at < 0.0:
			seated_at = i / 60.0
	var box := _box(chest, can)
	var square := can.global_basis.y.dot(chest.global_basis.y)
	note("can seated after %.2f s, upright %.4f, bottom %.4f m above the floor" % [seated_at, square, box.position.y - floor_y])
	check(seated_at >= 0.0 and seated_at < 1.5 and can.freeze, "a can dropped into the chest glides into a slot once it lands")
	check(square > 0.999 and absf(box.position.y - floor_y) < 0.001, "and stands square on the floor")
	var second := spawn(CAN, can.global_transform * (can.get_extent() * 0.5) + Vector3(0.0, 0.15, 0.0))
	await frames(120)
	var second_box := _box(chest, second)
	check(holder.is_in_slot(second) and absf(second_box.position.y - floor_y) < 0.001 and not second_box.intersects(box),
			"a can dropped on it goes into a free slot beside it")
	chest.queue_free()
	await frames(2)


## More than fits: the slots fill (each thing once, none overlapping), and the rest is held where
## it comes to rest, so nothing inside is left loose.
func fill_up() -> void:
	seed(11)
	var chest := await _open_empty_chest()
	var holder := chest.get_node("Contents") as ContainerContents
	var drops: Array[VoxelBody] = []
	for i in 10:
		var at := chest.global_transform * Vector3(chest.get_extent().x * (0.3 + 0.4 * (i % 2)), 0.45, chest.get_extent().z * 0.5)
		drops.append(spawn(RADIO, at))
		await frames(40)
	await frames(120)
	var slotted := drops.filter(func(item: VoxelBody) -> bool: return holder.is_in_slot(item))
	var resting := drops.filter(func(item: VoxelBody) -> bool: return ContainerContents.is_attached(item) and not holder.is_in_slot(item))
	var outside := drops.filter(func(item: VoxelBody) -> bool: return not ContainerContents.is_attached(item))
	var overlaps := 0
	for i in slotted.size():
		for j in range(i + 1, slotted.size()):
			if _box(chest, slotted[i]).grow(-0.001).intersects(_box(chest, slotted[j])):
				overlaps += 1
	note("10 radios: %d in slots, %d resting on them, %d not held (bounced out)" % [slotted.size(), resting.size(), outside.size()])
	# Squared up, four radios (14 x 6 voxels and a gap) fit the chest's 40 x 20 floor.
	check(slotted.size() >= 4 and slotted.size() < 10 and overlaps == 0, "the slots fill up, nothing overlapping (%d in slots)" % slotted.size())
	var loose_inside := outside.filter(func(item: VoxelBody) -> bool:
		return AABB(Vector3.ZERO, chest.get_extent()).has_point(chest.to_local(item.global_transform * (item.get_extent() * 0.5))))
	check(resting.size() > 0 and loose_inside.is_empty(), "what doesn't fit is held where it rests (%d loose inside)" % loose_inside.size())
	for item in drops:
		if is_instance_valid(item):
			item.queue_free()
	chest.queue_free()
	await frames(2)


## E on a can in an open fridge, with the real input: it slides out of the front and lands by
## the player, loose.
func take_out() -> void:
	var fridge := await spawn_clear(FRIDGE, Vector3(4.0, 0.02, -12.0), true, PI)
	await frames(20)
	var hinge := fridge.get_node("Hinge") as HingedDoor
	hinge.open()
	await frames(90)
	var holder := fridge.get_node("Contents") as ContainerContents
	var items := holder.get_items()
	# One on the top shelf, from a step back: lower ones are behind glass from standing height,
	# and close up the freezer box hides the back of the top shelf.
	items.sort_custom(func(a: VoxelBody, b: VoxelBody) -> bool: return _box(fridge, a).position.y > _box(fridge, b).position.y)
	var can := items[0]
	var centre := can.global_transform * (can.get_extent() * 0.5)
	var front := fridge.global_basis.z
	player.global_position = Vector3(centre.x, 0.05, centre.z) + front * 1.5
	var start := Vector2(centre.x - player.global_position.x, centre.z - player.global_position.z).length()
	player.rotation = Vector3.ZERO
	player.velocity = Vector3.ZERO
	await frames(2)
	player.head.look_at(centre)
	await frames(3)
	var prompt := player.interact.get_prompt()
	check(prompt == "[E] Take out" and player.interact.focus is TakeOutHandle, "looking at a can in the fridge offers \"%s\"" % prompt)
	tap(InputActions.INTERACT)
	await frames(90)
	var at := fridge.to_local(can.global_transform * (can.get_extent() * 0.5))
	var by_player := Vector2(can.global_position.x - player.global_position.x, can.global_position.z - player.global_position.z).length()
	note("the can is %.2f m out of the fridge, %.2f m from the player (was %.2f), on the floor: %s" % [at.z - fridge.get_extent().z, by_player, start, can.global_position.y < 0.1])
	check(not ContainerContents.is_attached(can) and not can.freeze and at.z > fridge.get_extent().z and by_player < start - 0.5,
			"E takes it out: it slides out of the front and lands by the player")
	_park_player()
	fridge.queue_free()
	await frames(2)


## Taking the can at the back of a vending lane brings out the one in front of it first.
func take_blocked() -> void:
	var vending := await spawn_clear(VENDING, Vector3(8.0, 0.02, -12.0), true)
	await frames(20)
	var holder := vending.get_node("Contents") as ContainerContents
	# The lane of the first can: same lane centre and tray.
	var lane: Array[VoxelBody] = []
	var cans := holder.get_items().filter(func(item: VoxelBody) -> bool: return item.preset.resource_path == CAN)
	var first := _box(vending, cans[0])
	for item: VoxelBody in cans:
		var box := _box(vending, item)
		if absf(box.get_center().x - first.get_center().x) < 0.02 and absf(box.position.y - first.position.y) < 0.001:
			lane.append(item)
	lane.sort_custom(func(a: VoxelBody, b: VoxelBody) -> bool: return _box(vending, a).position.z < _box(vending, b).position.z)
	var taken := holder.take(lane[0])
	check(lane.size() >= 2 and taken == lane[-1], "taking the back can of a lane brings out the front one first (%d in the lane)" % lane.size())
	await frames(60)
	check(not ContainerContents.is_attached(lane[-1]) and holder.is_in_slot(lane[0]), "and leaves the back one in its slot")
	vending.queue_free()
	await frames(2)


## Grabbing, cutting next to and editing an item let it go.
func releases() -> void:
	var chest := await spawn_clear(CHEST, Vector3(4.0, 0.02, -12.0), true)
	await frames(20)
	var holder := chest.get_node("Contents") as ContainerContents
	var items := holder.get_items()
	check(items.size() >= 3, "the chest has things inside (%d)" % items.size())
	if items.size() < 3:
		return
	var hinge := chest.get_node("Hinge") as HingedDoor
	hinge.open()
	await frames(90)

	# Grab one, with the real grab: aim at the top of each in turn until one is in clear view.
	var grabbed: VoxelBody = null
	for item in items:
		var top := item.global_transform * (item.get_extent() * 0.5) + Vector3.UP * item.get_extent().y * 0.5
		player.global_position = Vector3(top.x, 0.05, top.z + 0.7)
		player.rotation = Vector3.ZERO
		player.velocity = Vector3.ZERO
		await frames(2)
		player.head.look_at(top + Vector3.DOWN * 0.01)
		await frames(2)
		if player.grab.looked_at != item:
			continue
		press(InputActions.GRAB, true)
		await frames(3)
		grabbed = item
		break
	check(grabbed != null and player.grab.held == grabbed and not ContainerContents.is_attached(grabbed) and not grabbed.freeze,
			"grabbing a thing inside lets it go and the player holds it")
	press(InputActions.GRAB, false)
	_park_player()
	await frames(2)
	items.erase(grabbed)

	# A hole cut in the chest right under one, through the floor.
	var near := items[0]
	var under := near.global_transform * Vector3(near.get_extent().x * 0.5, 0.0, near.get_extent().z * 0.5) + Vector3.DOWN * 0.01
	chest.carve_sphere(under, 0.03)
	await frames(2)
	var others_kept := items.slice(2).all(func(item: VoxelBody) -> bool: return ContainerContents.is_attached(item))
	check(not ContainerContents.is_attached(near), "a hole cut next to a thing lets it go")

	# Anything that edits it (torch, blast).
	var edited := items[1]
	edited.carve_sphere(edited.global_transform * Vector3.ZERO, 0.01)
	await frames(2)
	check(not ContainerContents.is_attached(edited) and not edited.freeze, "cutting into a thing lets it go")
	note("others stayed seated through the hole: %s" % others_kept)
	chest.queue_free()
	await frames(2)


## Tipped shut, things stay; tipped open a little, they stay; past 35 degrees open, they spill.
func tilt() -> void:
	for setup: Array in [[false, 40.0], [true, 25.0], [true, 40.0]]:
		var open: bool = setup[0]
		var angle: float = setup[1]
		var chest := await spawn_clear(CHEST, Vector3(4.0, 0.02, -12.0), true)
		await frames(20)
		var holder := chest.get_node("Contents") as ContainerContents
		var items := holder.get_items()
		var hinge := chest.get_node("Hinge") as HingedDoor
		if open:
			hinge.open()
			await frames(90)
		chest.freeze = true
		# Front up, so an open lid leans further open rather than falling shut.
		chest.global_transform = chest.global_transform.rotated_local(Vector3.RIGHT, deg_to_rad(-angle)).translated(Vector3.UP * 0.3)
		await frames(30)
		check(holder.is_closed() != open, "the chest is %s" % ("open" if open else "shut"))
		var seated := items.filter(func(item: VoxelBody) -> bool: return ContainerContents.is_attached(item)).size()
		var spills := open and angle > 35.0
		check(items.size() > 0 and seated == (0 if spills else items.size()),
				"%s chest tipped %d degrees %s (%d of %d still seated)" % ["an open" if open else "a shut", angle,
				"spills its things" if spills else "keeps its things", seated, items.size()])
		for item in items:
			if is_instance_valid(item):
				item.queue_free()
		chest.queue_free()
		await frames(2)


## A shut locker turned upside down keeps its things; opened like that, it spills them.
func opened_upside_down() -> void:
	var locker := await spawn_clear(LOCKER, Vector3(4.0, 0.02, -12.0), true)
	await frames(20)
	var holder := locker.get_node("Contents") as ContainerContents
	var items := holder.get_items()
	locker.freeze = true
	locker.global_transform = Transform3D(Basis(Vector3.RIGHT, PI), locker.global_position + Vector3.UP * 1.2)
	await frames(30)
	var kept := items.filter(func(item: VoxelBody) -> bool: return ContainerContents.is_attached(item)).size()
	check(items.size() > 0 and kept == items.size(), "a shut locker upside down keeps its %d things" % items.size())
	(locker.get_node("Hinge") as HingedDoor).open()
	await frames(60)
	kept = items.filter(func(item: VoxelBody) -> bool: return is_instance_valid(item) and holder.is_in_slot(item)).size()
	check(kept == 0, "opened upside down, it spills them (%d still in slots)" % kept)
	for item in items:
		if is_instance_valid(item):
			item.queue_free()
	locker.queue_free()
	await frames(2)


## Far away: records; near: bodies, back where they were; damage kept; a cut far away wakes it.
func records() -> void:
	ContainerContents.records_enabled = true
	_park_player()
	var far := Vector3(12.0, 0.02, -12.0)
	var vending := await spawn_clear(VENDING, far, true)
	await frames(5)
	var holder := vending.get_node("Contents") as ContainerContents
	var count := holder.get_item_count()
	check(count > 0 and holder.get_record_count() == count and _count_near(CAN, far) == 0,
			"spawned %.0f m from the player, its %d things are records: no bodies made" % [player.global_position.distance_to(far), count])

	player.global_position = far + Vector3(0.0, 0.03, 6.0)
	await frames(30)
	var items := holder.get_items()
	var boxes := _boxes(vending, items)
	var in_slots := items.filter(func(item: VoxelBody) -> bool: return holder.is_in_slot(item)).size()
	check(holder.get_record_count() == 0 and items.size() == count and in_slots == count,
			"the player comes near: all %d made into bodies, seated in their slots" % count)

	# A can cut into comes loose, then settles back into a slot, damaged.
	var damaged := items[0]
	damaged.carve_sphere(damaged.global_transform * (damaged.get_extent() * Vector3(0.5, 1.0, 0.5)), 0.02)
	await frames(150)
	var damaged_count := damaged.solid_count
	_park_player()
	await frames(30)
	var kept := holder.get_items()
	check(holder.get_record_count() == count - 1 and kept.size() == 1 and kept[0] == damaged and _count_near(CAN, far) == 1,
			"the player walks off: the untouched ones become records again, the damaged one stays a body (%d records)" % holder.get_record_count())
	player.global_position = far + Vector3(0.0, 0.03, 6.0)
	await frames(30)
	var again := _boxes(vending, holder.get_items().filter(func(item: VoxelBody) -> bool: return item != damaged))
	var same := again.size() == boxes.size() - 1 and again.all(func(box: AABB) -> bool:
		return boxes.any(func(other: AABB) -> bool: return other.position.distance_to(box.position) < 0.001))
	check(same and is_instance_valid(damaged) and damaged.solid_count == damaged_count,
			"back again, every can is where it was, and the damaged one is as it was")

	# Far away, a cut next to one makes them all bodies at once, and frees the one by the cut.
	_park_player()
	await frames(30)
	var record_count := holder.get_record_count()
	var vs := vending.voxel_size
	var target: AABB = boxes[1]
	var hole := vending.global_transform * Vector3(target.get_center().x, target.position.y - vs * 0.5, target.get_center().z)
	vending.carve_sphere(hole, 0.03)
	await frames(2)
	var loose := holder.get_items().size() < holder.get_item_count() or holder.get_items().size() < count
	check(record_count > 0 and holder.get_record_count() == 0 and loose,
			"a cut far from the player turns the records into bodies at once and frees what is by it")
	vending.queue_free()
	ContainerContents.records_enabled = false
	await frames(2)


## Bodies of the preset at `path` within 2 m of `at`.
func _count_near(path: String, at: Vector3) -> int:
	return bodies().filter(func(body: VoxelBody) -> bool:
		return body.preset != null and body.preset.resource_path == path and body.global_position.distance_to(at) < 2.0).size()


func _boxes(container: VoxelBody, items: Array) -> Array[AABB]:
	var out: Array[AABB] = []
	for item: VoxelBody in items:
		out.append(_box(container, item))
	return out


## An open chest with nothing in it.
func _open_empty_chest() -> VoxelBody:
	var chest := await spawn_clear(CHEST, Vector3(4.0, 0.02, -12.0))
	await frames(20)
	var holder := chest.get_node("Contents") as ContainerContents
	for item in holder.get_items():
		item.queue_free()
	(chest.get_node("Hinge") as HingedDoor).open()
	await frames(90)
	return chest


func _park_player() -> void:
	player.global_position = Vector3(0.0, 0.05, 15.0)
	player.velocity = Vector3.ZERO


static func _contents_feature(path: String) -> ContentsFeature:
	var preset: ScrapPreset = load(path)
	for feature in preset.features:
		if feature is ContentsFeature:
			return feature
	return null


## The item's bounds in the container's space.
static func _box(container: VoxelBody, item: VoxelBody) -> AABB:
	return (container.global_transform.affine_inverse() * item.global_transform) * AABB(Vector3.ZERO, item.get_extent())
