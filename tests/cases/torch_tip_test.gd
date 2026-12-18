extends TestCase
## Torch tips: R switches only between tips the player owns (and drives the scanner while that
## is out); the wide nozzle cuts a wide, shallow strip and leaves salvage parts intact while the
## standard flame melts them.

const SPOT := Vector3(-6.0, 0.05, -14.0)

var player: Player
var torch: TorchTool
var standard: TorchTip = load("res://data/torch_tips/standard.tres")
var wide: TorchTip = load("res://data/torch_tips/wide_nozzle.tres")


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	torch = player.torch
	Unlocks.reset()
	await frames(60)  # the head settles to standing height
	await _switching()
	await _strip_shape()
	await _spares_parts()
	Unlocks.reset()


func _switching() -> void:
	check(torch.get_tip() == standard, "the torch starts with the standard tip")
	await tap(InputActions.TOOL_MODE)
	check(torch.get_tip() == standard, "R does nothing while no other tip is owned")
	var hud := level.find_child("GameHud", true, false) as GameHud
	Unlocks.grant(UnlockId.WIDE_NOZZLE)
	await frames(2)
	check(hud != null and hud.get_notice().contains("Wide nozzle"), "the HUD announces the new tip")
	await tap(InputActions.TOOL_MODE)
	check(torch.get_tip() == wide, "R switches to the wide nozzle once owned")
	await tap(InputActions.TOOL_MODE)
	check(torch.get_tip() == standard, "and back to the standard tip")
	await tap(InputActions.SCANNER)
	var mode := player.scanner.get_mode()
	await tap(InputActions.TOOL_MODE)
	check(player.scanner.get_mode() != mode and torch.get_tip() == standard,
			"with the scanner out, R changes its mode, not the torch tip")
	await tap(InputActions.SCANNER)
	Unlocks.revoke(UnlockId.WIDE_NOZZLE)
	torch.next_tip()
	check(torch.get_tip() == standard, "a tip no longer owned can't be used")
	Unlocks.grant(UnlockId.WIDE_NOZZLE)


## Same time on a fixed steel block with each tip: the strip's cut is wide and shallow, the
## flame's narrow and deep.
func _strip_shape() -> void:
	var flame := await _cut_block(standard)
	var strip := await _cut_block(wide)
	note("standard: %d voxels, %.3f m wide, %.3f m deep; wide nozzle: %d voxels, %.3f m wide, %.3f m deep" % [
			flame.count, flame.width, flame.depth, strip.count, strip.width, strip.depth])
	check(strip.count > 0, "the wide nozzle cuts")
	check(strip.width >= wide.strip_width * 0.8, "its cut is about as wide as the strip")
	check(strip.width > flame.width * 1.5, "wider than the standard flame's")
	check(strip.depth < flame.depth, "and shallower")


## Cuts a fresh fixed steel block in front of the player for 2 s; returns the removed voxels'
## spread across the view and along it.
func _cut_block(tip: TorchTip) -> Dictionary:
	player.global_position = SPOT
	player.rotation.y = 0.0
	player.head.rotation.x = 0.0
	await frames(5)
	var cam := player.camera
	var preset: VoxelBodyPreset = load("res://data/props/steel_block.tres")
	var block := preset.create_body()
	block.anchored = true
	var aim := cam.global_position - cam.global_basis.z * 0.9
	preset.place(block, level, Transform3D(player.global_basis, aim), VoxelBodyPreset.Pivot.CENTER)
	await frames(5)
	check(torch.use_tip(tip), "the torch takes the %s" % tip.display_name)
	var before := block.grid.cells.duplicate()
	press(InputActions.TORCH, true)
	await frames(120)
	press(InputActions.TORCH, false)
	await frames(2)
	var lateral := Vector2(INF, -INF)
	var along := Vector2(INF, -INF)
	var count := 0
	for i in before.size():
		if before[i] == VoxelGrid.EMPTY or block.grid.cells[i] != VoxelGrid.EMPTY:
			continue
		count += 1
		var p := block.to_global((Vector3(block.grid.position_of(i)) + Vector3.ONE * 0.5) * block.voxel_size)
		var offset := p - cam.global_position
		var x := offset.dot(cam.global_basis.x)
		var z := offset.dot(-cam.global_basis.z)
		lateral = Vector2(minf(lateral.x, x), maxf(lateral.y, x))
		along = Vector2(minf(along.x, z), maxf(along.y, z))
	var size := block.voxel_size
	block.queue_free()
	await frames(2)
	if count == 0:
		return {"count": 0, "width": 0.0, "depth": 0.0}
	return {"count": count, "width": lateral.y - lateral.x + size, "depth": along.y - along.x + size}


## An AC unit opened above and in front of its compressor (as in grab_test): the wide nozzle on
## the compressor heats it to a glow without melting any of it; the standard flame melts it.
func _spares_parts() -> void:
	var compressor: VoxelPart = load("res://data/parts/compressor.tres")
	player.global_position = SPOT
	player.rotation.y = 0.0
	player.head.rotation.x = 0.0
	await frames(5)
	var ac := spawn("res://data/props/ac_unit.tres", SPOT + Vector3(-0.3, -0.05, -1.2))
	await frames(20)
	var opening := []
	for y in range(17, 32):
		for x in range(27, 40):
			for z in range(5, 21):
				opening.append(Vector3i(x, y, z))
	cut(ac, opening, 0.012)
	await frames(30)
	var slot := ac.tags.parts.find(compressor)
	player.head.look_at(ac.to_global(Vector3(33.5, 16.5, 12.5) * ac.voxel_size))
	await frames(1)
	torch.use_tip(wide)
	var melted := [0]
	var count_melted := func(body: VoxelBody, cells: PackedInt32Array, _p: Vector3, _n: Vector3) -> void:
		if body == ac:
			melted[0] += cells.size()
	torch.melted.connect(count_melted)
	press(InputActions.TORCH, true)
	await frames(150)
	var peak := _part_peak_heat(ac, slot)
	press(InputActions.TORCH, false)
	await frames(2)
	var after_strip := ac.get_part_integrity(slot)
	note("wide nozzle on the compressor: integrity %.3f, peak heat %.2f, %d other voxels melted" % [
			after_strip, peak, melted[0]])
	check(after_strip == 1.0, "the wide nozzle leaves the compressor whole")
	check(peak > 0.9, "though it heats it to a glow")
	torch.use_tip(standard)
	press(InputActions.TORCH, true)
	await frames(150)
	press(InputActions.TORCH, false)
	await frames(2)
	torch.melted.disconnect(count_melted)
	note("standard flame on the compressor: integrity %.3f" % ac.get_part_integrity(slot))
	check(ac.get_part_integrity(slot) < 1.0, "the standard flame melts into it")
	ac.queue_free()


func _part_peak_heat(body: VoxelBody, slot: int) -> float:
	var peak := 0.0
	for i in body.grid.cells.size():
		if body.grid.cells[i] != VoxelGrid.EMPTY and body.grid.parts[i] == slot:
			peak = maxf(peak, body.heat.get_heat(body.grid.position_of(i)))
	return peak
