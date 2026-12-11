class_name VoxelBody
extends RigidBody3D
## A rigid body made of voxels that can be carved at runtime.
##
## The grid is split into CHUNK_SIZE^3 chunks. Each chunk owns one mesh and its own collision,
## and only chunks touched by an edit are rebuilt. The body origin is the grid's minimum corner.
##
## Cut feedback is immediate: carved voxels and the touched chunks update in the same call.
## Finding loose pieces and turning them into new bodies is background work that draws from
## VoxelBudget, a few milliseconds per physics frame. Small pieces usually finish within the
## same call; large ones (half a container) take a few frames to drop.
##
## Collision: Jolt rebuilds a body's whole compound shape on every shape add or remove, so the
## number of shape operations per edit matters more than anything else.
## - Anchored (frozen) bodies use one ConcavePolygonShape3D per chunk, updated in place.
## - Dynamic bodies cannot use concave shapes, so they use boxes; an edit only removes boxes
##   that changed and adds the new ones.

signal carved(removed_count: int)
## A loose piece was cut off this body and is now its own VoxelBody in the tree.
signal piece_detached(piece: VoxelBody)

const CHUNK_SIZE := 16
## Loose pieces smaller than this are deleted (they become "slag") instead of simulated.
const MIN_PIECE_VOXELS := 8
## Rebuilds touching at least this many chunks on a frozen body batch their shape changes.
const SHAPE_BATCH_MIN_CHUNKS := 6
const _SHADER := preload("res://voxel/voxel.gdshader")

## Edge length of one voxel in meters.
@export var voxel_size := 0.03
## Kilograms per cubic meter of voxel volume.
@export var density := 7850.0
## How much heat it takes to melt a voxel, relative to the torch's reference (1 = thin sheet).
## Thick plate or solid blocks should be higher.
@export var heat_resistance := 1.0
## Money per kilogram when melted down.
@export var value_per_kg := 1.0
## Name shown to the player.
@export var display_name := "Scrap"
## Anchored bodies are frozen in place. Pieces cut from them are always dynamic.
@export var anchored := false:
	set(value):
		anchored = value
		freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		freeze = value

var grid: VoxelGrid
var palette: PackedColorArray
var solid_count := 0
## Materials and parts (shared with pieces cut from this body). null if the object has none.
var tags: VoxelTags

var _sum := Vector3i.ZERO
## Solid voxels per material slot and per part slot (see VoxelTags).
var _material_counts := PackedInt32Array()
var _part_counts := PackedInt32Array()
var _chunk_dims := Vector3i.ZERO
var _chunk_counts := PackedInt32Array()
var _chunk_meshes: Array[MeshInstance3D] = []
## Dynamic bodies: per chunk, packed box key -> shape owner id.
var _chunk_boxes: Array[Dictionary] = []
## Anchored bodies: per chunk, the trimesh shape (null when the chunk has no owner yet).
var _chunk_trimesh: Array[ConcavePolygonShape3D] = []
var _chunk_trimesh_owner := PackedInt32Array()
var _dirty: Dictionary[int, bool] = {}
## Neighbour chunks of an edit: a face may have been exposed, but their voxels (and so their
## collision) did not change. Mesh only.
var _mesh_dirty: Dictionary[int, bool] = {}
## Chunks waiting for a rebuild within VoxelBudget (edits that don't need same-frame updates,
## like melting in the crucible). Many edits to one chunk cost a single rebuild this way.
var _deferred: Dictionary[int, bool] = {}
## Chunks whose mesh is current but whose box collision still has to be rebuilt (budgeted).
var _collision_queue: Dictionary[int, bool] = {}
var _visual: Node3D
var _tables_ready := false

var _splitter := VoxelSplitter.new()
## Cells next to removals that still need a split check.
var _pending_seeds := PackedInt32Array()
## Pieces being prepared, handed over one at a time in order.
var _preparing: Array[VoxelPieceBuild] = []
## Cells carved while pieces were being prepared; the hand-over uses it to fix up the copies.
var _removed_log := PackedInt32Array()

var heat: VoxelHeatField
## Melt value of the voxels removed by the last apply_heat() call (for slag payouts).
var last_melt_value := 0.0

static var _material: ShaderMaterial
static var _physics_material: PhysicsMaterial
var _heat_expire_timer := 0.0


func _init() -> void:
	heat = VoxelHeatField.new(self)


static func get_shader() -> Shader:
	return _SHADER


## Call before adding the body to the tree. p_tags: materials and parts, if the grid has them.
func setup(p_grid: VoxelGrid, p_palette: PackedColorArray, p_tags: VoxelTags = null) -> void:
	grid = p_grid
	palette = p_palette
	tags = p_tags if p_grid.has_tags() else null


func _ready() -> void:
	add_to_group(&"voxel_bodies")
	if grid == null:
		push_error("VoxelBody '%s' has no grid; call setup() before adding it to the tree." % name)
		return
	_ensure_visual()
	if not _tables_ready:
		_init_tables()
		var cells := grid.cells
		var tagged := tags != null
		for i in cells.size():
			if cells[i] != 0:
				if tagged:
					count_cell(grid.position_of(i), grid.materials[i], grid.parts[i])
				else:
					count_cell(grid.position_of(i))
		mark_all_dirty()
	_rebuild_dirty_chunks()
	_update_mass()
	if physics_material_override == null:
		if _physics_material == null:
			# Heavy steel: grips, does not bounce.
			_physics_material = PhysicsMaterial.new()
			_physics_material.friction = 0.8
			_physics_material.bounce = 0.0
		physics_material_override = _physics_material
	if heat.is_hot():
		heat.flush()
	set_process(heat.is_hot())


func _process(delta: float) -> void:
	VoxelHeatField.push_time()
	_heat_expire_timer += delta
	if _heat_expire_timer >= 0.5:
		_heat_expire_timer = 0.0
		if not heat.expire():
			set_process(false)


## Heats along a flame entering at world_point, heading along world_direction, reaching
## `depth` meters in. gain_per_second is the heat a cold voxel on the flame axis gains per
## second (1 = melting); heat_resistance divides it. radius and spread are in voxels.
## Voxels that reach melting point are removed. Returns how many melted.
func apply_heat(world_point: Vector3, world_direction: Vector3, depth: float, gain_per_second: float, delta: float, radius := 2.0, spread := 1.0) -> int:
	if grid == null or gain_per_second <= 0.0:
		return 0
	var t0 := Time.get_ticks_usec()
	var start := to_local(world_point) / voxel_size
	var direction := (global_basis.inverse() * world_direction).normalized()
	var melted := heat.add_heat(start, direction, depth / voxel_size, radius, spread, gain_per_second * delta / heat_resistance)
	heat.flush()
	set_process(true)
	last_melt_value = 0.0
	if melted.is_empty():
		return 0
	last_melt_value = value_of_cells(melted)
	var cells := grid.cells
	for idx in melted:
		cells[idx] = 0
	grid.cells = cells
	_finish_removal(melted, t0)
	return melted.size()


## Crucible heating for one chunk; see VoxelHeatField.add_crucible_heat. Melted voxels are
## removed. Returns [melted count, submerged voxel count, sum of submerged cell coordinates,
## melt value of what melted].
func apply_crucible_heat(ci: int, surface_y: float, submerged_target: float, depth_target: float,
		submerged_rate: float, radiant_target: float, radiant_falloff: float, radiant_rate: float,
		dt: float, wetted_height := 0.0) -> Array:
	if grid == null or ci >= _chunk_counts.size() or _chunk_counts[ci] == 0:
		return [0, 0, Vector3.ZERO, 0.0]
	var t0 := Time.get_ticks_usec()
	var y_per_voxel := Vector3(global_basis.x.y, global_basis.y.y, global_basis.z.y) * voxel_size
	var result := heat.add_crucible_heat(ci, global_position.y, y_per_voxel, surface_y,
			submerged_target, depth_target, submerged_rate, radiant_target, radiant_falloff,
			radiant_rate, dt, wetted_height)
	heat.flush()
	set_process(true)
	var melted: PackedInt32Array = result[0]
	var value := value_of_cells(melted)
	if not melted.is_empty():
		var cells := grid.cells
		for idx in melted:
			cells[idx] = 0
		grid.cells = cells
		# Melting doesn't need same-frame updates: queue the rebuild within the frame budget.
		_finish_removal(melted, t0, false)
	return [melted.size(), result[1], result[2], value]


## Indices of chunks that still hold voxels.
func get_solid_chunks() -> PackedInt32Array:
	var result := PackedInt32Array()
	for ci in _chunk_counts.size():
		if _chunk_counts[ci] > 0:
			result.append(ci)
	return result


## Mass of a single voxel in kilograms.
func get_voxel_mass() -> float:
	return voxel_size * voxel_size * voxel_size * density


## Money one voxel of the default material is worth when melted.
func get_voxel_value() -> float:
	return get_voxel_mass() * value_per_kg


## Money one voxel of a material slot is worth when melted.
func get_material_voxel_value(slot: int) -> float:
	if tags == null or slot == 0 or tags.materials[slot] == null:
		return get_voxel_value()
	return get_voxel_value() * tags.materials[slot].value_multiplier


## Money the whole body is worth when melted.
func get_value() -> float:
	if tags == null:
		return solid_count * get_voxel_value()
	var total := 0.0
	for slot in _material_counts.size():
		total += _material_counts[slot] * get_material_voxel_value(slot)
	return total


## Melt value of the given cells (by index). Works on cells already cleared, since materials
## stay in place.
func value_of_cells(indices: PackedInt32Array) -> float:
	if tags == null:
		return indices.size() * get_voxel_value()
	var total := 0.0
	var mats := grid.materials
	for idx in indices:
		total += get_material_voxel_value(mats[idx])
	return total


## Fraction of the part's original voxels still in this body (0 if none).
func get_part_integrity(slot: int) -> float:
	if tags == null or slot <= 0 or slot >= tags.parts.size() or tags.part_original[slot] == 0:
		return 0.0
	return float(_part_counts[slot]) / float(tags.part_original[slot])


## Parts in this body as [VoxelPart, integrity] pairs, ignoring tiny fragments.
func get_parts() -> Array:
	var out := []
	if tags == null:
		return out
	for slot in range(1, tags.parts.size()):
		var integrity := get_part_integrity(slot)
		if integrity > 0.05:
			out.append([tags.parts[slot], integrity])
	return out


## True once the parts in this body have been cut free: they make up at least
## SALVAGED_SHARE of it. A whole AC unit holds a compressor, but it isn't a compressor.
func is_salvaged() -> bool:
	if tags == null:
		return false
	var part_voxels := solid_count - _part_counts[0]
	return part_voxels > 0 and part_voxels >= solid_count * SALVAGED_SHARE


const SALVAGED_SHARE := 0.5


## What the parts in this body fetch in the parts bin (0 until they are cut free).
func get_part_value() -> float:
	if not is_salvaged():
		return 0.0
	var total := 0.0
	for entry in get_parts():
		total += (entry[0] as VoxelPart).value_at(entry[1])
	return total


## The parts bin pays for intact parts, and a fraction of melt value for everything else.
const PARTS_BIN_SCRAP_RATE := 0.3


func get_sale_value() -> float:
	return get_part_value() + get_value() * PARTS_BIN_SCRAP_RATE


func get_chunk_dims() -> Vector3i:
	return _chunk_dims


func get_chunk_origin(ci: int) -> Vector3i:
	return _chunk_origin(ci)


func get_chunk_mesh(ci: int) -> MeshInstance3D:
	return _chunk_meshes[ci]


func _physics_process(_delta: float) -> void:
	if not _deferred.is_empty() or not _collision_queue.is_empty():
		_rebuild_deferred()
	if _has_split_work():
		_process_split_work()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		# Pieces still being built live outside the tree; free them with their source.
		for piece in _preparing:
			if piece.body != null and not piece.body.is_inside_tree():
				piece.body.free()


## For pieces built over several frames before entering the tree.
func begin_offline_build(p_grid: VoxelGrid, p_palette: PackedColorArray, p_tags: VoxelTags = null) -> void:
	setup(p_grid, p_palette, p_tags)
	tags = p_tags
	_init_tables()
	_ensure_visual()


## Adds one solid cell to the bookkeeping (chunk, material and part counts, center of mass).
## Does not touch the grid.
func count_cell(p: Vector3i, material_slot := 0, part_slot := 0) -> void:
	_chunk_counts[chunk_index_of(p)] += 1
	_sum += p
	solid_count += 1
	if tags != null:
		_material_counts[material_slot] += 1
		_part_counts[part_slot] += 1


func mark_all_dirty() -> void:
	for ci in _chunk_counts.size():
		if _chunk_counts[ci] > 0:
			_dirty[ci] = true


## Rebuilds dirty chunks until the deadline. Returns true when none are left.
func rebuild_dirty_step(deadline_usec: int) -> bool:
	for ci: int in _dirty.keys():
		if Time.get_ticks_usec() >= deadline_usec:
			return false
		_rebuild_chunk(ci)
		_dirty.erase(ci)
	return true


func chunk_index_of(p: Vector3i) -> int:
	return _chunk_index(p / CHUNK_SIZE)


func _ensure_visual() -> void:
	if _visual != null:
		return
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = _SHADER
	_visual = Node3D.new()
	_visual.name = "Visual"
	_visual.scale = Vector3.ONE * voxel_size
	add_child(_visual)


func _init_tables() -> void:
	_chunk_dims = (grid.size + Vector3i.ONE * (CHUNK_SIZE - 1)) / CHUNK_SIZE
	var chunk_total := _chunk_dims.x * _chunk_dims.y * _chunk_dims.z
	_chunk_counts = PackedInt32Array()
	_chunk_counts.resize(chunk_total)
	_chunk_meshes.resize(chunk_total)
	_chunk_boxes.resize(chunk_total)
	for ci in chunk_total:
		_chunk_boxes[ci] = {}
	_chunk_trimesh.resize(chunk_total)
	_chunk_trimesh_owner.resize(chunk_total)
	solid_count = 0
	_sum = Vector3i.ZERO
	if tags != null:
		_material_counts = PackedInt32Array()
		_material_counts.resize(tags.materials.size())
		_part_counts = PackedInt32Array()
		_part_counts.resize(tags.parts.size())
	_tables_ready = true


func get_mass_kg() -> float:
	return mass


## Size of the occupied region in meters (uses the grid bounds, which is fine for pieces).
func get_extent() -> Vector3:
	return Vector3(grid.size) * voxel_size


## Removes every voxel whose center lies inside the sphere. Returns how many were removed.
func carve_sphere(world_center: Vector3, radius: float) -> int:
	if grid == null:
		return 0
	var t0 := Time.get_ticks_usec()
	var center := to_local(world_center) / voxel_size
	var r := radius / voxel_size
	var lo := Vector3i((center - Vector3.ONE * r).floor()).max(Vector3i.ZERO)
	var hi := Vector3i((center + Vector3.ONE * r).ceil()).min(grid.size - Vector3i.ONE)
	var r2 := r * r
	var cells := grid.cells
	var removed := PackedInt32Array()

	for z in range(lo.z, hi.z + 1):
		var dz := float(z) + 0.5 - center.z
		for y in range(lo.y, hi.y + 1):
			var dy := float(y) + 0.5 - center.y
			var row := y * grid.stride_y + z * grid.stride_z
			for x in range(lo.x, hi.x + 1):
				var dx := float(x) + 0.5 - center.x
				if dx * dx + dy * dy + dz * dz > r2:
					continue
				var idx := row + x
				if cells[idx] != 0:
					cells[idx] = 0
					removed.append(idx)

	if removed.is_empty():
		return 0
	grid.cells = cells
	_finish_removal(removed, t0)
	return removed.size()


## Shared tail of every removal: bookkeeping, immediate chunk rebuild, split work.
## immediate: rebuild the touched chunks and run split work now (player edits, so the cut is
## visible the same frame). Otherwise the chunks join the budgeted queue (crucible melting).
func _finish_removal(removed: PackedInt32Array, t0: int, immediate := true) -> void:
	_apply_removed(removed)
	# Whatever held the body up may be gone; a sleeping body would hang in the air.
	if not freeze:
		sleeping = false
	if not _preparing.is_empty():
		_removed_log.append_array(removed)
	_pending_seeds.append_array(_solid_neighbours(removed))
	if not immediate:
		for ci: int in _dirty:
			_deferred[ci] = true
		for ci: int in _mesh_dirty:
			_deferred[ci] = true
		_dirty.clear()
		_mesh_dirty.clear()
		carved.emit(removed.size())
		if solid_count == 0:
			queue_free()
		else:
			_update_mass()
		return
	var t1 := Time.get_ticks_usec()
	var timings := _rebuild_dirty_chunks(true)
	var t2 := Time.get_ticks_usec()

	# Small splits usually finish here, so a little offcut drops on the same frame as the cut.
	_process_split_work()
	var t3 := Time.get_ticks_usec()

	VoxelStats.record_edit(t1 - t0, t3 - t2, timings.x, timings.y, timings.z, removed.size())
	carved.emit(removed.size())
	if solid_count == 0:
		queue_free()
	else:
		_update_mass()


func _has_split_work() -> bool:
	return not _pending_seeds.is_empty() or _splitter.is_running() or not _preparing.is_empty()


## Rebuilds queued work until this frame's VoxelBudget runs out: pending collision first (it
## affects how things move), then queued chunks.
func _rebuild_deferred() -> void:
	var t0 := Time.get_ticks_usec()
	var deadline := VoxelBudget.deadline()
	var batch := _begin_shape_batch(_deferred.size())
	for ci: int in _collision_queue.keys():
		if Time.get_ticks_usec() >= deadline:
			break
		_collision_queue.erase(ci)
		_rebuild_chunk_boxes(ci)
	for ci: int in _deferred.keys():
		if Time.get_ticks_usec() >= deadline:
			break
		_deferred.erase(ci)
		_collision_queue.erase(ci)
		_rebuild_chunk(ci)
	_end_shape_batch(batch)
	VoxelBudget.report_used(Time.get_ticks_usec() - t0)


## Advances the split search and piece preparation within this frame's VoxelBudget.
func _process_split_work() -> void:
	var t0 := Time.get_ticks_usec()
	var deadline := VoxelBudget.deadline()
	var committed := false
	while Time.get_ticks_usec() < deadline:
		if not _preparing.is_empty():
			var piece := _preparing[0]
			if not piece.step(self, deadline):
				break
			_commit_piece(piece)
			_preparing.remove_at(0)
			committed = true
			if _preparing.is_empty():
				_removed_log.clear()
			continue
		if _splitter.is_running():
			if not _splitter.step(grid, deadline):
				break
			for piece_cells in _splitter.take_result():
				_preparing.append(VoxelPieceBuild.new(piece_cells))
			continue
		if not _pending_seeds.is_empty():
			# Frozen bodies keep everything that still touches their bottom layer.
			_splitter.begin(grid, _pending_seeds, freeze)
			_pending_seeds = PackedInt32Array()
			if not _splitter.is_running():
				_splitter.take_result()
			continue
		break

	if committed:
		_rebuild_dirty_chunks()
		if solid_count == 0:
			queue_free()
		else:
			_update_mass()
	var used := Time.get_ticks_usec() - t0
	VoxelBudget.report_used(used)
	VoxelStats.peak_background_usec = maxi(VoxelStats.peak_background_usec, used)


## Moves a prepared piece out of this body. Cheap: the expensive work happened in the piece.
func _commit_piece(piece: VoxelPieceBuild) -> void:
	VoxelStats.pieces_detached += 1
	var cells := grid.cells

	if piece.is_slag:
		var removed := PackedInt32Array()
		for idx in piece.cells:
			if cells[idx] != 0:
				cells[idx] = 0
				removed.append(idx)
		grid.cells = cells
		_apply_removed(removed)
		return

	var body := piece.body
	var lo := piece.lo
	# Cells carved after they were copied: remove them from the piece too. The carve already
	# took them off this body's counts, so take them out of the piece's delta as well.
	for idx in _removed_log:
		var p := grid.position_of(idx)
		var local := p - lo
		if body.grid.is_inside(local) and body.grid.get_cell(local) != 0:
			body.clear_cell(local)
			var ci := chunk_index_of(p)
			piece.source_chunk_delta[ci] -= 1
			piece.sum_delta -= p
			piece.count -= 1
			if tags != null:
				piece.material_delta[grid.materials[idx]] -= 1
				piece.part_delta[grid.parts[idx]] -= 1

	for idx in piece.cells:
		cells[idx] = 0
	grid.cells = cells
	_sum -= piece.sum_delta
	solid_count -= piece.count
	if tags != null:
		for slot in piece.material_delta.size():
			_material_counts[slot] -= piece.material_delta[slot]
		for slot in piece.part_delta.size():
			_part_counts[slot] -= piece.part_delta[slot]

	# Chunks along the cut were meshed ahead of time (against a grid copy without the piece).
	# Use them unless a later carve touched the chunk.
	var stale: Dictionary[int, bool] = {}
	for idx in _removed_log:
		_chunks_around(grid.position_of(idx), stale)
	var batch := _begin_shape_batch(piece.source_chunk_delta.size())
	for ci: int in piece.source_chunk_delta:
		_chunk_counts[ci] -= piece.source_chunk_delta[ci]
		if stale.has(ci) or not piece.source_prebuilt.has(ci):
			_dirty[ci] = true
		else:
			_apply_chunk(ci, piece.source_prebuilt[ci])
	_end_shape_batch(batch)

	# Split checks still waiting for cells that now belong to the piece move with it.
	var keep := PackedInt32Array()
	for s in _pending_seeds:
		var local := grid.position_of(s) - lo
		if body.grid.is_inside(local) and body.grid.get_cell(local) != 0:
			body._pending_seeds.append(body.grid.index_of(local))
		else:
			keep.append(s)
	_pending_seeds = keep

	if body.solid_count <= 0 or get_parent() == null:
		body.free()
		return
	heat.transfer_to(body, lo)
	get_parent().add_child(body, true)
	body.global_transform = global_transform * Transform3D(Basis.IDENTITY, Vector3(lo) * voxel_size)
	if not freeze:
		var lever := body.global_transform * body.center_of_mass - global_transform * center_of_mass
		body.linear_velocity = linear_velocity + angular_velocity.cross(lever)
		body.angular_velocity = angular_velocity
	piece_detached.emit(body)


## Clears one cell and updates bookkeeping. For fix-ups, not bulk edits.
func clear_cell(p: Vector3i) -> void:
	var idx := grid.index_of(p)
	var cells := grid.cells
	if cells[idx] == 0:
		return
	cells[idx] = 0
	grid.cells = cells
	_apply_removed(PackedInt32Array([idx]))


func _apply_removed(removed: PackedInt32Array) -> void:
	var tagged := tags != null
	var mats := grid.materials
	var parts := grid.parts
	for idx in removed:
		var p := grid.position_of(idx)
		_chunk_counts[chunk_index_of(p)] -= 1
		_sum -= p
		solid_count -= 1
		if tagged:
			_material_counts[mats[idx]] -= 1
			_part_counts[parts[idx]] -= 1
		_mark_dirty_around(p)


## Marks the chunk holding p for a full rebuild, and neighbouring chunks whose faces it could
## expose for a mesh-only rebuild.
func _mark_dirty_around(p: Vector3i) -> void:
	_chunks_around(p, _mesh_dirty)
	_dirty[chunk_index_of(p)] = true


func _chunks_around(p: Vector3i, out: Dictionary[int, bool]) -> void:
	var c := p / CHUNK_SIZE
	var l := p - c * CHUNK_SIZE
	out[_chunk_index(c)] = true
	if l.x == 0 and c.x > 0:
		out[_chunk_index(c - Vector3i(1, 0, 0))] = true
	if l.x == CHUNK_SIZE - 1 and c.x + 1 < _chunk_dims.x:
		out[_chunk_index(c + Vector3i(1, 0, 0))] = true
	if l.y == 0 and c.y > 0:
		out[_chunk_index(c - Vector3i(0, 1, 0))] = true
	if l.y == CHUNK_SIZE - 1 and c.y + 1 < _chunk_dims.y:
		out[_chunk_index(c + Vector3i(0, 1, 0))] = true
	if l.z == 0 and c.z > 0:
		out[_chunk_index(c - Vector3i(0, 0, 1))] = true
	if l.z == CHUNK_SIZE - 1 and c.z + 1 < _chunk_dims.z:
		out[_chunk_index(c + Vector3i(0, 0, 1))] = true


func _solid_neighbours(removed: PackedInt32Array) -> PackedInt32Array:
	var seeds := PackedInt32Array()
	var cells := grid.cells
	var offsets: Array[Vector3i] = [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0),
		Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1),
	]
	for idx in removed:
		var p := grid.position_of(idx)
		for o in offsets:
			var q := p + o
			if grid.is_inside(q):
				var qi := grid.index_of(q)
				if cells[qi] != 0:
					seeds.append(qi)
	return seeds


## Rebuilds dirty chunks now. Returns (mesh usec, collision usec, chunk count).
## defer_boxes: on dynamic bodies, queue box collision for the budget instead (the cut must be
## visible this frame; collision a frame or two later is not noticeable).
func _rebuild_dirty_chunks(defer_boxes := false) -> Vector3i:
	var mesh_time := 0
	var collision_time := 0
	var count := _dirty.size()
	var batch := _begin_shape_batch(count)
	for ci: int in _mesh_dirty:
		if _dirty.has(ci):
			continue
		var t := Time.get_ticks_usec()
		var arrays: Array = []
		if _chunk_counts[ci] > 0:
			arrays = build_chunk_arrays(grid, ci)
		_apply_chunk_mesh(ci, arrays)
		if freeze:
			# Trimesh collision is built from the mesh, so keep it in step (cheap, in place).
			_rebuild_chunk_trimesh(ci, arrays)
		mesh_time += Time.get_ticks_usec() - t
	_mesh_dirty.clear()
	for ci: int in _dirty:
		# Rebuilt now, so no longer waiting in the budgeted queue.
		_deferred.erase(ci)
		if defer_boxes and not freeze:
			var t := Time.get_ticks_usec()
			var arrays: Array = []
			if _chunk_counts[ci] > 0:
				arrays = build_chunk_arrays(grid, ci)
			_apply_chunk_mesh(ci, arrays)
			mesh_time += Time.get_ticks_usec() - t
			_collision_queue[ci] = true
		else:
			var times := _rebuild_chunk(ci)
			mesh_time += times.x
			collision_time += times.y
			_collision_queue.erase(ci)
	_dirty.clear()
	_end_shape_batch(batch)
	return Vector3i(mesh_time, collision_time, count)


## Jolt rebuilds a body's compound shape after every shape add or remove while the body is in
## the physics space, but defers it while the body is outside. For many changes on a frozen
## body, step outside the space and back. Only frozen bodies: they have no velocity to lose, and
## this runs before the physics step, so contacts are unaffected.
func _begin_shape_batch(chunk_count: int) -> RID:
	if not freeze or chunk_count < SHAPE_BATCH_MIN_CHUNKS or not is_inside_tree():
		return RID()
	var space := PhysicsServer3D.body_get_space(get_rid())
	PhysicsServer3D.body_set_space(get_rid(), RID())
	return space


func _end_shape_batch(space: RID) -> void:
	if space.is_valid():
		PhysicsServer3D.body_set_space(get_rid(), space)


## Returns (mesh usec, collision usec).
func _rebuild_chunk(ci: int) -> Vector2i:
	var t0 := Time.get_ticks_usec()
	var arrays: Array = []
	if _chunk_counts[ci] > 0:
		arrays = build_chunk_arrays(grid, ci)
	_apply_chunk_mesh(ci, arrays)
	var t1 := Time.get_ticks_usec()
	_apply_chunk_collision(ci, arrays)
	return Vector2i(t1 - t0, Time.get_ticks_usec() - t1)


## Meshes chunk ci of the given grid (this body's grid, or a same-sized preview copy).
func build_chunk_arrays(view: VoxelGrid, ci: int) -> Array:
	var origin := _chunk_origin(ci)
	return VoxelChunkMesher.build(view, origin, _chunk_extent(origin), palette)


## Count of solid cells in chunk ci.
func get_chunk_count(ci: int) -> int:
	return _chunk_counts[ci]


func _apply_chunk(ci: int, arrays: Array) -> void:
	_apply_chunk_mesh(ci, arrays)
	_apply_chunk_collision(ci, arrays)


func _apply_chunk_collision(ci: int, arrays: Array) -> void:
	if freeze:
		_rebuild_chunk_trimesh(ci, arrays)
	else:
		_rebuild_chunk_boxes(ci)


func _apply_chunk_mesh(ci: int, arrays: Array) -> void:
	var instance := _chunk_meshes[ci]
	if arrays.is_empty():
		if instance != null:
			instance.queue_free()
			_chunk_meshes[ci] = null
		return

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _material)
	if instance == null:
		instance = MeshInstance3D.new()
		instance.name = "Chunk%d" % ci
		_visual.add_child(instance)
		_chunk_meshes[ci] = instance
		heat.attach(ci, instance)
	instance.mesh = mesh


func _rebuild_chunk_trimesh(ci: int, arrays: Array) -> void:
	var shape := _chunk_trimesh[ci]
	if arrays.is_empty():
		if shape != null:
			remove_shape_owner(_chunk_trimesh_owner[ci])
			_chunk_trimesh[ci] = null
		return
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var faces := PackedVector3Array()
	faces.resize(indices.size())
	for i in indices.size():
		faces[i] = vertices[indices[i]] * voxel_size
	if shape == null:
		shape = ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		var owner_id := create_shape_owner(self)
		shape_owner_add_shape(owner_id, shape)
		_chunk_trimesh[ci] = shape
		_chunk_trimesh_owner[ci] = owner_id
	else:
		# In-place update: no shape add/remove, so no compound rebuild per shape.
		shape.set_faces(faces)


func _rebuild_chunk_boxes(ci: int) -> void:
	var old: Dictionary = _chunk_boxes[ci]
	var fresh := {}
	if _chunk_counts[ci] > 0:
		var origin := _chunk_origin(ci)
		var boxes := VoxelBoxBuilder.build(grid, origin, _chunk_extent(origin))
		for i in range(0, boxes.size(), 2):
			var key := _box_key(boxes[i], boxes[i + 1])
			if old.has(key):
				fresh[key] = old[key]
				old.erase(key)
				continue
			var box_size := Vector3(boxes[i + 1]) * voxel_size
			var shape := BoxShape3D.new()
			shape.size = box_size
			var owner_id := create_shape_owner(self)
			shape_owner_set_transform(owner_id, Transform3D(Basis.IDENTITY, Vector3(boxes[i]) * voxel_size + box_size * 0.5))
			shape_owner_add_shape(owner_id, shape)
			fresh[key] = owner_id
	for key: int in old:
		remove_shape_owner(old[key])
	_chunk_boxes[ci] = fresh


## Packs a box into one int: 12 bits per min component, 5 bits per (size - 1).
static func _box_key(box_min: Vector3i, box_size: Vector3i) -> int:
	return box_min.x | (box_min.y << 12) | (box_min.z << 24) \
			| ((box_size.x - 1) << 36) | ((box_size.y - 1) << 41) | ((box_size.z - 1) << 46)


func _update_mass() -> void:
	var voxel_volume := voxel_size * voxel_size * voxel_size
	mass = maxf(solid_count * voxel_volume * density, 0.05)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = (Vector3(_sum) / float(solid_count) + Vector3.ONE * 0.5) * voxel_size


func _chunk_index(c: Vector3i) -> int:
	return c.x + c.y * _chunk_dims.x + c.z * _chunk_dims.x * _chunk_dims.y


@warning_ignore("integer_division")
func _chunk_origin(ci: int) -> Vector3i:
	var plane := _chunk_dims.x * _chunk_dims.y
	var z := ci / plane
	var rem := ci - z * plane
	var y := rem / _chunk_dims.x
	return Vector3i(rem - y * _chunk_dims.x, y, z) * CHUNK_SIZE


func _chunk_extent(origin: Vector3i) -> Vector3i:
	return (grid.size - origin).min(Vector3i.ONE * CHUNK_SIZE)
