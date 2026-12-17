extends TestCase
## Storage: things rest on perforated shelves, small things fall through the holes, a shelf cut
## loose falls with what is on it, and the shelving's collision stays light enough for the
## player to brush past; a chest holds loose things that slide about but stay inside when it is
## shaken, its lid opens upwards and stays open, cash can be pocketed, and cutting along the
## hinge takes the lid off.

const SHELVING := "res://data/props/shelving.tres"
const CHEST := "res://data/props/chest.tres"
const CASH := "res://data/props/cash_wad.tres"
const SHELF_LEVELS := [7, 35, 63, 91]


func run() -> void:
	await load_level()
	await _shelving()
	await _chest()
	await _hinge_cut()


## Every VoxelBody whose centre is inside the given body's box (local space, with a margin).
func inside(container: VoxelBody, margin := 0.0) -> Array[VoxelBody]:
	var out: Array[VoxelBody] = []
	var box := AABB(Vector3.ZERO, container.get_extent()).grow(margin)
	for body in bodies():
		if body != container and box.has_point(container.to_local(_center(body))):
			out.append(body)
	return out


func _center(body: VoxelBody) -> Vector3:
	return body.global_transform * (body.get_extent() * 0.5)


func _spawn_anchored(path: String, at: Vector3, yaw := 0.0) -> VoxelBody:
	var preset: VoxelBodyPreset = load(path)
	var body := preset.create_body()
	body.anchored = true
	return preset.place(body, level, Transform3D(Basis(Vector3.UP, yaw), at))


func _shelving() -> void:
	seed(7)
	var shelf := _spawn_anchored(SHELVING, Vector3(-6.0, 0.0, -6.0))
	await frames(10)
	# The collision surface ignores colours: the weathered render mesh was 28k triangles here,
	# and the player's movement near it cost several ms a tick.
	var triangles := 0
	for owner_id in shelf.get_shape_owners():
		for k in shelf.shape_owner_get_shape_count(owner_id):
			var shape := shelf.shape_owner_get_shape(owner_id, k) as ConcavePolygonShape3D
			if shape != null:
				@warning_ignore("integer_division")
				triangles += shape.get_faces().size() / 3
	check(triangles > 0 and triangles < 8000, "the shelving's collision is light (%d triangles)" % triangles)
	# Things on the top shelf stand above the shelving's bounds.
	var items := inside(shelf, 0.2)
	note("%d things on the shelves" % items.size())
	check(items.size() >= 3, "the shelves come with things on them")
	var heights := {}
	for item in items:
		heights[item] = item.global_position.y
	await frames(120)
	var drifted := 0
	for item in items:
		if not is_instance_valid(item) or absf(item.global_position.y - heights[item]) > 0.03:
			drifted += 1
	check(drifted == 0, "everything rests where it was put (%d moved)" % drifted)

	# The shelves are perforated (4 cm holes), but collide paved (VoxelBody.collision_pave): a
	# 2 cm cube dropped over a hole rests on the shelf like one dropped over a bar.
	var vs := shelf.voxel_size
	var top := 90
	var over_hole := shelf.to_global(Vector3(11.0, top + 4, 11.0) * vs)        # hole cells 10-11
	var over_bar := shelf.to_global(Vector3(9.5, top + 4, 9.5) * vs)          # bar row 9
	var on_hole := _drop_cube(over_hole)
	var on_bar := _drop_cube(over_bar)
	await frames(90)
	var surface := shelf.to_global(Vector3(0, top + 1, 0) * vs).y
	note("cube over a hole at %.2f m, over a bar at %.2f m (shelf top %.2f m)" % [on_hole.global_position.y, on_bar.global_position.y, surface])
	check(absf(on_hole.global_position.y - surface) < 0.03,
			"a small thing over a hole rests on the shelf (it collides paved)")
	check(absf(on_bar.global_position.y - surface) < 0.03, "and so does one over a bar")

	# Cut the top shelf loose along both ends; it falls onto the one below with its load.
	var before := bodies().size()
	for x in [3.5, 46.5]:
		for z in range(0, 26, 2):
			shelf.carve_sphere(shelf.to_global(Vector3(x, 89.5, z) * vs), 0.045)
	var worst := 0
	var piece: VoxelBody = null
	for i in 120:
		var t0 := Time.get_ticks_usec()
		await frames(1)
		worst = maxi(worst, Time.get_ticks_usec() - t0)
		if piece == null:
			for body in bodies():
				if body.preset == shelf.preset and body != shelf and body.solid_count > 500 \
						and body.global_position.distance_to(shelf.global_position) < 2.0:
					piece = body
	check(piece != null, "the top shelf comes loose as its own body")
	if piece == null:
		return
	note("loose shelf: %d voxels, %d collision boxes; worst frame %.1f ms, %d bodies before, %d after" % [
			piece.solid_count, piece.get_shape_owners().size(), worst / 1000.0, before, bodies().size()])
	var lower := shelf.to_global(Vector3(0, 63, 0) * vs).y
	check(piece.global_position.y > lower - 0.05 and piece.global_position.y < lower + 0.25,
			"and lands on the shelf below (%.2f m)" % piece.global_position.y)


func _drop_cube(at: Vector3) -> VoxelBody:
	var preset := VoxelBodyPreset.new()
	var source := VoxelHollowBoxSource.new()
	source.size = Vector3i.ONE
	source.solid = true
	preset.source = source
	preset.density = 2000.0
	return preset.spawn(level, Transform3D(Basis.IDENTITY, at), VoxelBodyPreset.Pivot.CENTER)


func _chest() -> void:
	seed(23)
	var chest := spawn(CHEST, Vector3(6.0, 0.02, -6.0))
	await frames(30)
	var hinge := chest.get_node_or_null("Hinge") as HingedDoor
	check(hinge != null and hinge.is_merged(), "the shut lid is part of the chest's body")
	if hinge == null:
		return
	var loose := inside(chest)
	var local_before := loose.map(func(b: VoxelBody) -> Vector3: return chest.to_local(_center(b)))
	note("%d loose things inside: %s" % [loose.size(), ", ".join(loose.map(func(b: VoxelBody) -> String: return b.get_display_name()))])
	check(loose.size() >= 2, "it has loose things inside")

	# Shake it about with the lid shut, about as hard as dragging it around or a nearby bang:
	# nothing gets out.
	for i in 8:
		var side := 1.0 if i % 2 == 0 else -1.0
		chest.linear_velocity += Vector3(side * 1.5, 1.0, side * 0.5)
		chest.angular_velocity += Vector3(side * 1.0, 0.0, side * 2.0)
		await frames(15)
	await frames(90)
	var still := inside(chest, 0.01)
	note("after shaking: %d of %d inside, chest moved to %s" % [still.size(), loose.size(), chest.global_position])
	var rattled := 0.0
	for i in loose.size():
		if is_instance_valid(loose[i]):
			rattled = maxf(rattled, chest.to_local(_center(loose[i])).distance_to(local_before[i]))
	note("things moved up to %.2f m inside the chest" % rattled)
	check(rattled < 0.01 and loose.all(func(b: VoxelBody) -> bool: return ContainerContents.is_attached(b)),
			"the things inside ride along with it, attached")
	check(still.size() == loose.size(), "shaking it with the lid shut keeps everything inside")
	check(hinge.get_angle() < deg_to_rad(5.0), "the lid stayed shut")

	# Open: the lid swings up past vertical and stays there.
	var front_before := chest.to_global(Vector3(chest.get_extent().x * 0.5, chest.get_extent().y, chest.get_extent().z)).y
	hinge.open()
	var lid := hinge.door
	await frames(90)
	var front_after := lid.to_global(Vector3(lid.get_extent().x * 0.5, 0.0, lid.get_extent().z)).y
	note("lid at %.0f degrees, front edge rose %.2f m" % [rad_to_deg(hinge.get_angle()), front_after - front_before])
	check(hinge.get_angle() > deg_to_rad(90.0) and front_after - front_before > 0.3, "the lid opens upwards")
	await frames(60)
	check(hinge.get_angle() > deg_to_rad(90.0), "and stays open")

	# Cash inside can be pocketed.
	var cash := _first_cash(chest)
	if cash == null:
		cash = spawn(CASH, chest.to_global(Vector3(0.45, 0.05, 0.25)))
		await frames(20)
	var collectible := cash.get_node_or_null("Collectible") as Collectible
	check(collectible != null, "a wad of cash can be picked up (%s)" % (collectible.get_prompt() if collectible else ""))
	if collectible == null:
		return
	var money := Wallet.money
	collectible.interact(self)
	await frames(2)
	check(Wallet.money - money >= 24.0 and not is_instance_valid(cash), "taking it pays $%.2f" % (Wallet.money - money))


func _hinge_cut() -> void:
	var chest := spawn(CHEST, Vector3(8.0, 0.02, -6.0))
	await frames(30)
	var hinge := chest.get_node("Hinge") as HingedDoor
	var vs := chest.voxel_size
	# A nick at one end of the hinge: it still holds.
	for x in [3.0, 4.5]:
		chest.carve_sphere(chest.to_global(Vector3(x, 20.0, 1.0) * vs), 0.035)
	await frames(10)
	check(hinge.is_attached(), "a nick in the hinge leaves the lid on")
	# Along the whole hinge line: the shut lid rests on the rim, part of the chest, until it is
	# opened; then it comes off and can't be opened any more.
	for x in range(0, 47, 2):
		chest.carve_sphere(chest.to_global(Vector3(x, 20.0, 1.0) * vs), 0.035)
	await frames(10)
	hinge.open()
	var lid := hinge.door
	await frames(2)
	check(not is_instance_valid(hinge) or not hinge.is_attached(), "cutting along the hinge takes the lid off")
	check(is_instance_valid(lid) and lid.get_node_or_null("Handle") == null, "and it no longer opens")
	# Lift it off: nothing holds it.
	var start := lid.global_position
	lid.apply_central_impulse(Vector3(0.0, 3.0, 0.0) * lid.mass)
	await frames(20)
	check(lid.global_position.y - start.y > 0.2, "it lifts off freely (%.2f m)" % (lid.global_position.y - start.y))


func _first_cash(chest: VoxelBody) -> VoxelBody:
	for body in inside(chest):
		if body.get_node_or_null("Collectible") != null:
			return body
	return null
