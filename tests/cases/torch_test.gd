extends TestCase
## The real torch on a fixed steel block in front of the player: it cuts, throws slag beads,
## and the beads pay out when they reach the player.


func run() -> void:
	await load_level()
	var player := get_tree().get_first_node_in_group(Player.GROUP) as Player
	var beads := level.get_node("Gameplay/SlagBeads") as SlagBeads
	var cam := player.camera
	await frames(60)  # the head settles to standing height
	var preset: VoxelBodyPreset = load("res://data/props/steel_block.tres")
	var block := preset.create_body()
	block.anchored = true
	var aim := cam.global_position - cam.global_basis.z * 0.9
	preset.place(block, level, Transform3D(player.global_basis, aim), VoxelBodyPreset.Pivot.CENTER)
	await frames(5)
	var before := block.solid_count
	var money := Wallet.money
	var slag := Slag.amount
	var most_beads := 0
	Input.action_press(InputActions.TORCH)
	for i in 120:
		await frames(1)
		most_beads = maxi(most_beads, beads.get_count())
	Input.action_release(InputActions.TORCH)
	await frames(120)
	note("melted %d voxels, up to %d beads in flight" % [before - block.solid_count, most_beads])
	check(block.solid_count < before, "the torch melts voxels")
	check(most_beads > 0, "cutting throws slag beads")
	check(beads.get_count() == 0 and Wallet.money == money, "beads reach the player, and pay no money")
	note("slag %.2f for %d voxels" % [Slag.amount - slag, before - block.solid_count])
	check(absf(Slag.amount - slag - (before - block.solid_count) * Appraisal.STEEL_YIELD * beads.recovery) < 0.01,
			"half the slag of what the torch melted")
