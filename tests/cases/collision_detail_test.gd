extends TestCase
## Simple collision for moving bodies (VoxelBody.collision_detail): a moving body collides as
## one simple shape (a box for boxy things, else a convex hull; a slab for sheets) until the
## player aims at it or holds it, then as its exact voxel boxes for a moment after. An open
## container collides exactly (things go in and out); shut, it is simple again. The torch cuts
## a simple body where its voxels are.

const DRUM := "res://data/props/oil_drum.tres"
const CRATE := "res://data/props/small_crate.tres"
const SHEET := "res://data/props/steel_plate.tres"
const FRIDGE := "res://data/props/fridge.tres"
const CHEST := "res://data/props/chest.tres"

var player: Player


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	_park()
	await simple_shapes()
	await aim_and_hold()
	await torch_on_simple()
	await containers()
	await switch_cost()


## Shapes in use (not disabled) on a body.
static func shapes(body: VoxelBody) -> int:
	var count := 0
	for owner_id in body.get_shape_owners():
		if not body.is_shape_owner_disabled(owner_id):
			count += body.shape_owner_get_shape_count(owner_id)
	return count


func simple_shapes() -> void:
	var drum := spawn(DRUM, Vector3(6.0, 0.02, -14.0))
	var crate := spawn(CRATE, Vector3(7.5, 0.02, -14.0))
	var sheet := spawn(SHEET, Vector3(9.0, 0.05, -14.0))
	await frames(5)
	check(not drum.is_collision_detailed() and shapes(drum) == 1 and shapes(crate) == 1 and shapes(sheet) == 1,
			"loose bodies collide as one simple shape each")
	check(drum._collision.get_simple_shape() is ConvexPolygonShape3D, "a drum's is the hull of its voxels")
	check(crate._collision.get_simple_shape() is BoxShape3D, "a crate's is a box")
	var slab := sheet._collision.get_simple_shape() as BoxShape3D
	var thin := minf(slab.size.x, minf(slab.size.y, slab.size.z)) if slab != null else 0.0
	check(slab != null and is_equal_approx(thin, VoxelBody.min_collision_thickness), "a sheet's is a slab %.2f m thick" % thin)
	await frames(90)
	check(drum.global_position.y > -0.05 and crate.global_position.y > -0.05 and sheet.global_position.y > -0.05,
			"and they rest on the floor")
	for body in [drum, crate, sheet]:
		body.queue_free()


func aim_and_hold() -> void:
	var drum := spawn(CRATE, Vector3(6.0, 0.02, -14.0))
	await frames(30)
	var centre := drum.global_transform * (drum.get_extent() * 0.5)
	await _look(centre + Vector3(0.0, 0.0, 1.3), centre)
	check(drum.is_collision_detailed() and shapes(drum) > 1, "looking at it, it collides exactly (%d boxes)" % shapes(drum))
	player.head.rotation.x = deg_to_rad(60.0)
	await frames(30)
	check(drum.is_collision_detailed(), "it stays exact a moment after looking away")
	await frames(60)
	check(not drum.is_collision_detailed() and shapes(drum) == 1, "then goes back to its simple shape")
	await _look(centre + Vector3(0.0, 0.0, 1.3), centre)
	press(InputActions.GRAB, true)
	await frames(5)
	player.head.rotation.x = deg_to_rad(10.0)
	await frames(150)
	check(player.grab.held == drum and drum.is_collision_detailed(), "held, it collides exactly the whole time")
	press(InputActions.GRAB, false)
	player.head.rotation.x = deg_to_rad(60.0)
	await frames(120)
	check(not drum.is_collision_detailed(), "let go and not looked at, it is simple again")
	drum.queue_free()
	_park()


func torch_on_simple() -> void:
	var crate := spawn(CRATE, Vector3(6.0, 0.02, -14.0))
	await frames(60)
	var before := crate.solid_count
	var centre := crate.global_transform * (crate.get_extent() * 0.5)
	await _look(centre + Vector3(0.0, 0.3, 0.9), centre)
	press(InputActions.TORCH, true)
	await frames(120)
	press(InputActions.TORCH, false)
	await frames(2)
	check(crate.solid_count < before, "the torch cuts a body that was simple (%d -> %d voxels)" % [before, crate.solid_count])
	crate.queue_free()
	_park()


func containers() -> void:
	var chest := spawn(CHEST, Vector3(6.0, 0.02, -14.0))
	await frames(30)
	check(not chest.is_collision_detailed(), "a shut chest is simple")
	var hinge := chest.get_node("Hinge") as HingedDoor
	hinge.open()
	await frames(60)
	check(chest.is_collision_detailed(), "opened, it collides exactly (its inside matters)")
	hinge.close()
	await frames(240)
	check(not chest.is_collision_detailed(), "shut again, it goes back to simple")
	chest.queue_free()


func switch_cost() -> void:
	# Clear ground (things from the checks above lie at x 6).
	var fridge := spawn(FRIDGE, Vector3(9.0, 0.02, -16.5))
	await frames(30)
	var t := Time.get_ticks_usec()
	fridge.request_detailed_collision()
	var to_exact := (Time.get_ticks_usec() - t) / 1000.0
	var boxes := shapes(fridge)
	fridge._detail_until = 1
	await frames(2)
	check(to_exact < 10.0 and shapes(fridge) == 1, "switching a fridge to exact takes %.1f ms, and back" % to_exact)
	fridge.queue_free()


## Stands the player on the floor at `from` (x, z) and looks at `at`.
func _look(from: Vector3, at: Vector3) -> void:
	player.global_position = Vector3(from.x, 0.05, from.z)
	player.velocity = Vector3.ZERO
	await frames(2)
	player.head.look_at(at)
	await frames(3)


func _park() -> void:
	player.global_position = Vector3(0.0, 0.05, 15.0)
	player.velocity = Vector3.ZERO
	player.head.rotation = Vector3.ZERO
