extends TestCase
## Torch tips: R switches only between tips the player owns (and drives the scanner while that
## is out); the wide nozzle cuts a wide, shallow strip, turns vertical with Q, and heats salvage
## parts less: exposed to it a compressor loses less than to the standard flame.

const SPOT := Vector3(-6.0, 0.05, -14.0)

var player: Player
var torch: TorchTool
var standard: TorchTip = load("res://data/torch_tips/standard.tres")
var wide: TorchTip = load("res://data/torch_tips/wide_nozzle.tres")
var precision: TorchTip = load("res://data/torch_tips/precision.tres")


func run() -> void:
	await load_level()
	player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	torch = player.torch
	Unlocks.reset()
	await frames(60)  # the head settles to standing height
	await _switching()
	await _turning()
	await _strip_shape()
	await _thin_cut()
	await _parts_take_less()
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
	Unlocks.grant(UnlockId.SCANNER)
	Unlocks.grant(UnlockId.SCANNER_WIRES)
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
	Unlocks.grant(UnlockId.PRECISION_TIP)


func _turning() -> void:
	torch.use_tip(standard)
	await tap(InputActions.ROTATE_TOOL)
	check(not torch.is_strip_vertical(), "Q does nothing with the standard tip")
	torch.use_tip(wide)
	var axis := torch.get_strip_axis()
	check(axis.dot(torch.global_basis.x) > 0.99, "the strip starts horizontal")
	await tap(InputActions.ROTATE_TOOL)
	check(torch.is_strip_vertical(), "Q turns it vertical")
	await frames(15)
	check(absf(torch.get_strip_axis().dot(torch.global_basis.y)) > 0.99, "it turns within a few frames")
	await tap(InputActions.ROTATE_TOOL)
	await frames(15)
	check(not torch.is_strip_vertical() and torch.get_strip_axis().dot(torch.global_basis.x) > 0.99,
			"and back to horizontal")


## Same time on a fixed steel block with each tip: the strip's cut is wide and shallow, the
## flame's narrow and deep; turned vertical, the strip's cut is tall and narrow.
func _strip_shape() -> void:
	var flame := await _cut_block(standard)
	var strip := await _cut_block(wide)
	note("standard: %d voxels, %.3f m wide, %.3f m deep; wide nozzle: %d voxels, %.3f m wide, %.3f m deep" % [
			flame.count, flame.width, flame.depth, strip.count, strip.width, strip.depth])
	check(strip.count > 0, "the wide nozzle cuts")
	check(strip.width >= wide.strip_width * 0.8, "its cut is about as wide as the strip")
	check(strip.width > flame.width * 1.5, "wider than the standard flame's")
	check(strip.depth < flame.depth, "and shallower")
	torch.use_tip(wide)
	await tap(InputActions.ROTATE_TOOL)
	await frames(15)
	var upright := await _cut_block(wide)
	await tap(InputActions.ROTATE_TOOL)
	await frames(15)
	note("vertical wide nozzle: %d voxels, %.3f m wide, %.3f m tall" % [upright.count, upright.width, upright.height])
	check(upright.height >= wide.strip_width * 0.8 and upright.width < upright.height * 0.5,
			"turned vertical it cuts a tall, narrow strip")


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
	var vertical := Vector2(INF, -INF)
	var along := Vector2(INF, -INF)
	var count := 0
	for i in before.size():
		if before[i] == VoxelGrid.EMPTY or block.grid.cells[i] != VoxelGrid.EMPTY:
			continue
		count += 1
		var p := block.to_global((Vector3(block.grid.position_of(i)) + Vector3.ONE * 0.5) * block.voxel_size)
		var offset := p - cam.global_position
		var x := offset.dot(cam.global_basis.x)
		var y := offset.dot(cam.global_basis.y)
		var z := offset.dot(-cam.global_basis.z)
		lateral = Vector2(minf(lateral.x, x), maxf(lateral.y, x))
		vertical = Vector2(minf(vertical.x, y), maxf(vertical.y, y))
		along = Vector2(minf(along.x, z), maxf(along.y, z))
	var size := block.voxel_size
	block.queue_free()
	await frames(2)
	if count == 0:
		return {"count": 0, "width": 0.0, "height": 0.0, "depth": 0.0}
	return {"count": count, "width": lateral.y - lateral.x + size, "height": vertical.y - vertical.x + size,
			"depth": along.y - along.x + size}


## The precision tip cuts a shallower hole than the standard flame, and no wider.
func _thin_cut() -> void:
	var flame := await _cut_block(standard)
	var thin := await _cut_block(precision)
	note("precision tip: %d voxels, %.3f m wide, %.3f m deep; standard: %d, %.3f, %.3f" % [
			thin.count, thin.width, thin.depth, flame.count, flame.width, flame.depth])
	check(thin.count > 0 and thin.count < flame.count, "the precision tip takes out less metal")
	check(thin.depth < flame.depth * 0.6 and thin.width <= flame.width, "in a shallower hole, no wider")


## An AC unit opened above and in front of its compressor (as in grab_test), the same exposure
## for each tip on a fresh unit: the wide nozzle scorches the compressor, the standard flame
## melts into it deeper.
func _parts_take_less() -> void:
	var lost_wide := await _compressor_loss(wide)
	var lost_flame := await _compressor_loss(standard)
	var lost_thin := await _compressor_loss(precision)
	note("compressor lost %.1f%% to the wide nozzle, %.1f%% to the standard flame, %.1f%% to the precision tip" % [
			lost_wide * 100.0, lost_flame * 100.0, lost_thin * 100.0])
	check(lost_thin < lost_flame * 0.6, "the precision tip spares parts too")
	check(lost_wide > 0.0, "the wide nozzle does damage parts")
	check(lost_wide < lost_flame * 0.6, "but much less than the standard flame")


func _compressor_loss(tip: TorchTip) -> float:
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
	torch.use_tip(tip)
	press(InputActions.TORCH, true)
	await frames(150)
	press(InputActions.TORCH, false)
	await frames(2)
	var lost := 1.0 - ac.get_part_integrity(slot)
	ac.queue_free()
	await frames(2)
	return lost
