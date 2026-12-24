extends TestCase
## Bodies stay put while the player aims at and cuts them. Tools trace voxels (VoxelRaycast), so
## aiming or cutting never switches a body to its exact boxes: those, awake, crept along the
## floor (a drum being cut walked 15-60 cm in 10 s). The player only pushes what they move into,
## not what they stand against. Measured at the default Jolt penetration slop (0.02); 0.002
## made exact boxes creep ~30 cm in 10 s even uncut.

const SPOT := Vector3(7.0, 0.0, -19.0)
const DRUM := "res://data/props/oil_drum.tres"
const CHEMICAL := "res://data/props/chemical_drum.tres"
const CRATE := "res://data/props/small_crate.tres"

var player: Player


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	await voxel_rays()
	# Stronger and wider than the game gets, so it cuts fast.
	var heat_rate := player.torch.heat_rate
	var radius := player.torch.heat_radius_voxels
	player.torch.heat_rate = 70.0
	player.torch.heat_radius_voxels = 4.0
	Upgrades.changed.emit(UpgradeId.TORCH_POWER)
	await cutting_stays_put(DRUM, false, 1.05, "an oil drum")
	await cutting_stays_put(CHEMICAL, false, 0.6, "a chemical drum, the player against it")
	await cutting_stays_put(CHEMICAL, true, 1.05, "a chemical drum on its side")
	player.torch.heat_rate = heat_rate
	player.torch.heat_radius_voxels = radius
	Upgrades.changed.emit(UpgradeId.TORCH_POWER)
	await standing_against_doesnt_push()


func voxel_rays() -> void:
	var crate := await _spawn_clear(CRATE, Basis.IDENTITY)
	var centre := crate.global_transform * (crate.get_extent() * 0.5)
	var space := crate.get_world_3d().direct_space_state
	var from := centre + Vector3(0.0, 0.0, 1.5)
	var hit := VoxelRaycast.cast(space, from, centre - Vector3(0.0, 0.0, 1.0), PhysicsLayers.WORLD)
	check(hit.get("collider") == crate and crate.grid.get_cell(hit.cell) != VoxelGrid.EMPTY,
			"a voxel ray stops on a solid voxel of a simple body")
	var front := from.distance_to(hit.position)
	# A hole through the front wall: the simple box still covers it, the voxel ray goes through.
	crate.carve_sphere(hit.position, 0.08)
	await frames(5)
	var plain := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, centre - Vector3(0.0, 0.0, 1.0), PhysicsLayers.WORLD))
	var through := VoxelRaycast.cast(space, from, centre - Vector3(0.0, 0.0, 1.0), PhysicsLayers.WORLD)
	note("front wall at %.2f m; through the hole the voxel ray hits at %.2f m, the physics ray at %.2f m" % [front, from.distance_to(through.get("position", from)), from.distance_to(plain.get("position", from))])
	check(not crate.is_collision_detailed(), "the crate is still simple after the cut")
	check(through.get("collider") == crate and from.distance_to(through.position) > front + 0.1,
			"through a cut hole the voxel ray reaches the inside")
	crate.queue_free()
	await frames(2)


func cutting_stays_put(path: String, side: bool, stand: float, what: String) -> void:
	var basis := Basis(Vector3.RIGHT, deg_to_rad(90.0)) if side else Basis.IDENTITY
	var drum := await _spawn_clear(path, basis)
	var centre := drum.global_transform * (drum.get_extent() * 0.5)
	player.global_position = Vector3(centre.x, 0.05, centre.z + stand)
	player.velocity = Vector3.ZERO
	await frames(2)
	player.head.look_at(centre)
	await frames(3)
	var start := drum.global_position
	var solid := drum.solid_count
	var detailed := 0
	press(InputActions.TORCH, true)
	for f in 300:
		await frames(1)
		player.head.look_at(centre + Vector3(sin(f / 300.0 * TAU) * 0.15, 0.0, 0.0))
		if drum.is_collision_detailed():
			detailed += 1
	press(InputActions.TORCH, false)
	await frames(2)
	var moved := drum.global_position.distance_to(start)
	note("%s: cut %d voxels, moved %.4f m, exact %d of 300 frames" % [what, solid - drum.solid_count, moved, detailed])
	check(solid - drum.solid_count > 50, "the torch cuts %s" % what)
	check(moved < 0.01, "and it stays where it is (%.1f cm)" % (moved * 100.0))
	drum.queue_free()
	_park()
	await frames(2)


func standing_against_doesnt_push() -> void:
	var crate := await _spawn_clear(CRATE, Basis.IDENTITY)
	var centre := crate.global_transform * (crate.get_extent() * 0.5)
	var half := crate.get_extent().z * 0.5
	# Pressed into its side (overlapping: the controller pushes itself out every frame), not walking.
	player.global_position = Vector3(centre.x, 0.05, centre.z + half + 0.3)
	player.velocity = Vector3.ZERO
	await frames(2)
	player.head.look_at(centre)
	var start := crate.global_position
	await frames(120)
	var still := crate.global_position.distance_to(start)
	press(InputActions.MOVE_FORWARD, true)
	await frames(60)
	press(InputActions.MOVE_FORWARD, false)
	var walked := crate.global_position.distance_to(start)
	note("standing against a crate moved it %.4f m; walking into it %.2f m" % [still, walked])
	check(still < 0.002, "standing against a crate doesn't push it")
	check(walked > 0.1, "walking into it does")
	crate.queue_free()
	_park()
	await frames(2)


func _spawn_clear(path: String, basis: Basis) -> VoxelBody:
	for body in bodies():
		if not body.freeze and body.global_position.distance_to(SPOT) < 3.0:
			body.queue_free()
	_park()
	await frames(2)
	var preset: VoxelBodyPreset = load(path)
	var body := preset.spawn(level, Transform3D(basis, SPOT + Vector3(0.0, 0.6, 0.0)), VoxelBodyPreset.Pivot.CENTER)
	await frames(150)
	return body


func _park() -> void:
	player.global_position = Vector3(0.0, 0.05, 15.0)
	player.velocity = Vector3.ZERO
	player.head.rotation = Vector3.ZERO
