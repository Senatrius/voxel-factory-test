class_name VoxelHeatField
extends RefCounted
## Per-voxel heat for one VoxelBody. Heat is 0 (cold) to 1 (melting point).
##
## Each voxel stores the heat it had at the time it was last heated: (h0, t0). Its heat at time t
## is h0 * exp(-cooling_rate * (t - t0)), so nothing has to run per frame to cool voxels down.
## The shader uses the same formula with the voxel_time global, so the glow fades on the GPU.
## Data lives per hot chunk as a 16 x 256 RGF texture (x, y + z * 16) -> (h0, t0).

const _CHUNK := VoxelChunkLayout.SIZE
const _MASK := VoxelChunkLayout.MASK
const _SHIFT := VoxelChunkLayout.SHIFT
## Hot voxels gain heat faster: gain is multiplied by (1 + PREHEAT_BONUS * heat).
const PREHEAT_BONUS := 1.5
## Heat below this counts as cold; a chunk is dropped once all of it is guaranteed below this.
const COLD := 0.02
## How fast the flame loses heating power with depth, per voxel.
const DEPTH_FADE := 0.15
const _GLOBAL_TIME := &"voxel_time"

## Exponential cooling rate per second. Larger = glow fades faster.
static var cooling_rate := 0.35
static var _time_frame := -1

var _body: VoxelBody
var _data: Dictionary[int, PackedFloat32Array] = {}
var _last_heated: Dictionary[int, float] = {}
var _materials: Dictionary[int, ShaderMaterial] = {}
var _textures: Dictionary[int, ImageTexture] = {}
var _needs_upload: Dictionary[int, bool] = {}
## Hottest voxel per chunk as (h0, t0), decaying like a voxel: a cheap "how hot is this chunk".
var _peaks: Dictionary[int, Vector2] = {}


func _init(body: VoxelBody) -> void:
	_body = body


static func now() -> float:
	return Time.get_ticks_usec() / 1000000.0


## Keeps the shader's voxel_time global in sync. Cheap to call from every hot body.
static func push_time() -> void:
	var frame := Engine.get_process_frames()
	if frame != _time_frame:
		_time_frame = frame
		RenderingServer.global_shader_parameter_set(_GLOBAL_TIME, now())


func is_hot() -> bool:
	return not _data.is_empty()


## Current heat of the voxel at grid position p.
func get_heat(p: Vector3i) -> float:
	var ci := _body.chunks.index_of_cell(p)
	if not _data.has(ci):
		return 0.0
	var data := _data[ci]
	var li := _local_index(p)
	return data[li] * exp(-cooling_rate * (now() - data[li + 1]))


## Heat of the hottest voxel in chunk ci right now (approximate: the hottest written, cooled
## since). Cheap; for things that react to heat, like hazards.
func get_chunk_peak(ci: int) -> float:
	if not _peaks.has(ci):
		return 0.0
	var peak := _peaks[ci]
	return peak.x * exp(-cooling_rate * (now() - peak.y))


## Adds heat to every voxel within radius of center (grid units): heat * (1 - distance / radius),
## so the middle gets all of it. Hot voxels absorb more (PREHEAT_BONUS), materials resist.
## Returns grid indices of voxels that reached melting point.
func add_heat_sphere(center: Vector3, radius: float, heat: float) -> PackedInt32Array:
	var native := VoxelNativeBridge.get_native()
	if native != null:
		var t_now := now()
		return _apply_native(native.heat_sphere(_body.grid.cells, _body.grid.size, _body.get_chunk_counts(),
				_body.grid.materials, _inverse_resistance(), _data, center, radius, heat, t_now, cooling_rate), t_now)
	var melted := PackedInt32Array()
	var grid := _body.grid
	var cells := grid.cells
	var layout := _body.chunks
	var lo := Vector3i((center - Vector3.ONE * radius).floor()).max(Vector3i.ZERO)
	var hi := Vector3i((center + Vector3.ONE * radius).ceil()).min(grid.size - Vector3i.ONE)
	if lo.x > hi.x or lo.y > hi.y or lo.z > hi.z:
		return melted
	var t := now()
	var cool := cooling_rate
	var tagged := grid.has_tags()
	var mats := grid.materials
	var inv_resist := _inverse_resistance()
	# Chunk by chunk, skipping empty ones: blasts are big, and most of a hollow object is air.
	for cz in range(lo.z >> _SHIFT, (hi.z >> _SHIFT) + 1):
		for cy in range(lo.y >> _SHIFT, (hi.y >> _SHIFT) + 1):
			for cx in range(lo.x >> _SHIFT, (hi.x >> _SHIFT) + 1):
				var ci := layout.index(Vector3i(cx, cy, cz))
				if _body.get_chunk_count(ci) == 0:
					continue
				var origin := Vector3i(cx, cy, cz) * _CHUNK
				var c_lo := origin.max(lo)
				var c_hi := (origin + Vector3i.ONE * (_CHUNK - 1)).min(hi)
				var had_data := _data.has(ci)
				var data := _take(ci)
				var peak := 0.0
				var touched := false
				for z in range(c_lo.z, c_hi.z + 1):
					for y in range(c_lo.y, c_hi.y + 1):
						var row := y * grid.stride_y + z * grid.stride_z
						for x in range(c_lo.x, c_hi.x + 1):
							var idx := row + x
							if cells[idx] == VoxelGrid.EMPTY:
								continue
							var d := (Vector3(float(x) + 0.5, float(y) + 0.5, float(z) + 0.5) - center).length()
							if d >= radius:
								continue
							var li := ((x & _MASK) + ((y & _MASK) << _SHIFT) + ((z & _MASK) << (_SHIFT * 2))) * 2
							var h := data[li] * exp(-cool * (t - data[li + 1]))
							var gain := heat * (1.0 - d / radius) * (inv_resist[mats[idx]] if tagged else 1.0)
							h += gain * (1.0 + PREHEAT_BONUS * h)
							if h >= 1.0:
								melted.append(idx)
								h = 1.0
							data[li] = h
							data[li + 1] = t
							peak = maxf(peak, h)
							touched = true
				if had_data or touched:
					_data[ci] = data
				if touched:
					_needs_upload[ci] = true
					_last_heated[ci] = t
					_note_peak(ci, peak, t)
	return melted


## Adds heat along a short flame: a capsule from `start` along `direction` (unit vector) for
## `depth` voxels, all in grid units. Heat fades with distance from the flame axis (spread) and
## gently with depth. gain is the heat added to a cold voxel on the axis at the start.
## part_scale: a multiplier per part slot (256 entries; empty = none): voxels of slot s get
## part_scale[s] of the heat. Returns grid indices of voxels that reached melting point.
func add_heat(start: Vector3, direction: Vector3, depth: float, radius: float, spread: float, gain: float,
		part_scale := PackedFloat32Array()) -> PackedInt32Array:
	var native := VoxelNativeBridge.get_native()
	if native != null:
		var t_now := now()
		return _apply_native(native.heat_capsule(_body.grid.cells, _body.grid.size, _body.grid.materials,
				_inverse_resistance(), _data, start, direction, depth, radius, spread, gain, t_now, cooling_rate,
				_body.grid.parts, part_scale), t_now)
	var melted := PackedInt32Array()
	var grid := _body.grid
	var cells := grid.cells
	var end := start + direction * depth
	var lo := Vector3i((start.min(end) - Vector3.ONE * radius).floor()).max(Vector3i.ZERO)
	var hi := Vector3i((start.max(end) + Vector3.ONE * radius).ceil()).min(grid.size - Vector3i.ONE)
	var r2 := radius * radius
	var inv_spread2 := 1.0 / (spread * spread)
	var t := now()
	var cool := cooling_rate
	var dims := _body.chunks.dims
	var cur_ci := -1
	var cur := PackedFloat32Array()
	var cur_peak := 0.0
	var tagged := grid.has_tags()
	var mats := grid.materials
	var inv_resist := _inverse_resistance()
	var scaled := tagged and part_scale.size() >= 256
	var parts := grid.parts

	for z in range(lo.z, hi.z + 1):
		for y in range(lo.y, hi.y + 1):
			var row := y * grid.stride_y + z * grid.stride_z
			for x in range(lo.x, hi.x + 1):
				var idx := row + x
				if cells[idx] == VoxelGrid.EMPTY:
					continue
				var v := Vector3(float(x) + 0.5, float(y) + 0.5, float(z) + 0.5) - start
				var along := clampf(v.dot(direction), 0.0, depth)
				var d2 := (v - direction * along).length_squared()
				if d2 > r2:
					continue
				var ci := (x >> _SHIFT) + (y >> _SHIFT) * dims.x + (z >> _SHIFT) * dims.x * dims.y
				if ci != cur_ci:
					if cur_ci >= 0:
						_data[cur_ci] = cur
						_note_peak(cur_ci, cur_peak, t)
					cur_peak = 0.0
					cur_ci = ci
					cur = _take(ci)
					_needs_upload[ci] = true
					_last_heated[ci] = t
				var li := ((x & _MASK) + ((y & _MASK) << _SHIFT) + ((z & _MASK) << (_SHIFT * 2))) * 2
				var h := cur[li] * exp(-cool * (t - cur[li + 1]))
				var w := exp(-d2 * inv_spread2) * exp(-along * DEPTH_FADE)
				if tagged:
					w *= inv_resist[mats[idx]]
				if scaled:
					w *= part_scale[parts[idx]]
				h += gain * w * (1.0 + PREHEAT_BONUS * h)
				if h >= 1.0:
					melted.append(idx)
					h = 1.0
				cur_peak = maxf(cur_peak, h)
				cur[li] = h
				cur[li + 1] = t
	if cur_ci >= 0:
		_data[cur_ci] = cur
		_note_peak(cur_ci, cur_peak, t)
	return melted


## Bath heating for chunk ci (see VoxelBath). base_y and y_per_voxel map grid coordinates to
## world height: world_y = base_y + dot(y_per_voxel, cell + 0.5). Adds the melted cells and the
## submerged count to `result`; does not remove anything.
func add_bath_heat(ci: int, base_y: float, y_per_voxel: Vector3, bath: VoxelBath, dt: float,
		result: VoxelBath.Result) -> void:
	var grid := _body.grid
	var native := VoxelNativeBridge.get_native()
	if native != null:
		var t_now := now()
		var inv := _inverse_resistance()
		var sub := PackedFloat32Array()
		var rad := PackedFloat32Array()
		for slot in inv.size():
			sub.append(1.0 - exp(-bath.submerged_rate * dt * inv[slot] / _body.heat_resistance))
			rad.append(1.0 - exp(-bath.radiant_rate * dt * inv[slot] / _body.heat_resistance))
		var settings := PackedFloat64Array([bath.surface_y, -bath.wetted_height, bath.submerged_target,
				bath.depth_target, bath.radiant_target, 1.0 / bath.radiant_falloff])
		var out: Array = native.heat_bath(grid.cells, grid.size, grid.materials, _data, ci,
				_body.chunks.origin(ci), _body.chunks.extent(ci), base_y, y_per_voxel, settings, sub, rad, t_now, cooling_rate)
		result.melted.append_array(out[0])
		result.submerged_count += out[1]
		result.submerged_sum += Vector3(out[2])
		if out[3]:
			_needs_upload[ci] = true
			_last_heated[ci] = t_now
			_note_peak(ci, out[4], t_now)
		return
	var cells := grid.cells
	var origin := _body.chunks.origin(ci)
	var extent := _body.chunks.extent(ci)
	var t := now()
	var cool := cooling_rate
	var resistance := _body.heat_resistance
	var tagged := grid.has_tags()
	var mats := grid.materials
	var inv_resist := _inverse_resistance()
	var sub_steps := PackedFloat32Array()
	var rad_steps := PackedFloat32Array()
	for slot in inv_resist.size():
		sub_steps.append(1.0 - exp(-bath.submerged_rate * dt * inv_resist[slot] / resistance))
		rad_steps.append(1.0 - exp(-bath.radiant_rate * dt * inv_resist[slot] / resistance))
	# Everything the loop reads, as locals: a property read on an object (bath, result, grid)
	# costs far more than a local in GDScript, and this runs for every voxel of the chunk.
	var surface_y := bath.surface_y
	var wetted := -bath.wetted_height
	var submerged_target := bath.submerged_target
	var depth_target := bath.depth_target
	var radiant_target := bath.radiant_target
	var inv_falloff := 1.0 / bath.radiant_falloff
	var stride_y := grid.stride_y
	var stride_z := grid.stride_z
	var dx := y_per_voxel.x
	var data := _take(ci)
	var touched := false
	var peak := 0.0
	var submerged_count := 0
	var submerged_sum := Vector3i.ZERO
	var melted := result.melted

	for lz in extent.z:
		var z := origin.z + lz
		var lz_bits := lz << (_SHIFT * 2)
		for ly in extent.y:
			var y := origin.y + ly
			var row := y * stride_y + z * stride_z
			var row_y := base_y + y_per_voxel.y * (float(y) + 0.5) + y_per_voxel.z * (float(z) + 0.5)
			var li_row := (ly << _SHIFT) + lz_bits
			for lx in extent.x:
				var x := origin.x + lx
				var idx := row + x
				if cells[idx] == VoxelGrid.EMPTY:
					continue
				var depth := surface_y - (row_y + dx * (float(x) + 0.5))
				var li := (lx + li_row) * 2
				# The pool holds its heat: no cooling for voxels it heated a moment ago. Voxels
				# that arrive hot (fresh cuts) cool normally until the pool takes over.
				var stored := data[li]
				var elapsed := t - data[li + 1]
				var h := stored if elapsed < 1.0 else stored * exp(-cool * elapsed)
				if depth > 0.0:
					submerged_count += 1
					submerged_sum += Vector3i(x, y, z)
				var slot := mats[idx] if tagged else 0
				if depth > wetted:
					h += (submerged_target + depth_target * maxf(depth, 0.0) - h) * sub_steps[slot]
				else:
					var target := radiant_target * exp(depth * inv_falloff)
					if target > h:
						h += (target - h) * rad_steps[slot]
					else:
						h = stored * exp(-cool * elapsed)
				if h >= 1.0:
					melted.append(idx)
					h = 1.0
				peak = maxf(peak, h)
				data[li] = h
				data[li + 1] = t
				touched = true
	result.melted = melted
	result.submerged_count += submerged_count
	result.submerged_sum += Vector3(submerged_sum)
	if touched:
		_needs_upload[ci] = true
		_last_heated[ci] = t
		_note_peak(ci, peak, t)
	_data[ci] = data


## Writes one voxel's raw state (used when heat moves into a cut-off piece).
func set_raw(p: Vector3i, h0: float, t0: float) -> void:
	var ci := _body.chunks.index_of_cell(p)
	var data := _take(ci)
	var li := _local_index(p)
	data[li] = h0
	data[li + 1] = t0
	_data[ci] = data
	_needs_upload[ci] = true
	_last_heated[ci] = maxf(_last_heated.get(ci, 0.0), t0)
	_note_peak(ci, h0, t0)


## Sets voxels (grid indices) to a heat, as of now.
func set_many(indices: PackedInt32Array, h: float) -> void:
	var t := now()
	var by_chunk: Dictionary[int, PackedInt32Array] = {}
	for idx in indices:
		var p := _body.grid.position_of(idx)
		var ci := _body.chunks.index_of_cell(p)
		if not by_chunk.has(ci):
			by_chunk[ci] = PackedInt32Array()
		by_chunk[ci].append(_local_index(p))
	for ci in by_chunk:
		var data := _take(ci)
		for li in by_chunk[ci]:
			data[li] = h
			data[li + 1] = t
		_data[ci] = data
		_needs_upload[ci] = true
		_last_heated[ci] = t
		_note_peak(ci, h, t)


## Copies heat of voxels now belonging to `piece` (whose grid starts at lo in this grid).
func transfer_to(piece: VoxelBody, lo: Vector3i) -> void:
	var t := now()
	var native := VoxelNativeBridge.get_native()
	if native != null:
		var out: Array = native.transfer_heat(_data, _body.grid.size, piece.grid.cells, piece.grid.size, lo, t, cooling_rate, COLD)
		var data: Dictionary = out[0]
		var touched: PackedInt32Array = out[1]
		var peaks: PackedFloat32Array = out[2]
		var last: PackedFloat32Array = out[3]
		var into := piece.heat
		for i in touched.size():
			var ci := touched[i]
			into._data[ci] = data[ci]
			into._needs_upload[ci] = true
			into._last_heated[ci] = maxf(into._last_heated.get(ci, 0.0), last[i])
			into._note_peak(ci, peaks[i * 2], peaks[i * 2 + 1])
		return
	for ci: int in _data:
		var data := _data[ci]
		var origin := _body.chunks.origin(ci)
		for i in VoxelChunkLayout.VOLUME:
			var h0 := data[i * 2]
			if h0 * exp(-cooling_rate * (t - data[i * 2 + 1])) < COLD:
				continue
			var local := origin + VoxelChunkLayout.local_position(i) - lo
			if piece.grid.is_inside(local) and piece.grid.get_cell(local) != 0:
				piece.heat.set_raw(local, h0, data[i * 2 + 1])


## Uploads changed chunks to their textures; a chunk that just got hot gets a heat material (a
## copy of the body's material with its heat texture).
func flush() -> void:
	for ci: int in _needs_upload:
		if not _data.has(ci):
			continue
		var image := Image.create_from_data(_CHUNK, _CHUNK * _CHUNK, false, Image.FORMAT_RGF, _data[ci].to_byte_array())
		var texture: ImageTexture = _textures.get(ci)
		if texture != null:
			texture.update(image)
			continue
		texture = ImageTexture.create_from_image(image)
		_textures[ci] = texture
		var material := _body.get_render_material().duplicate() as ShaderMaterial
		material.set_shader_parameter(&"has_heat", true)
		material.set_shader_parameter(&"heat_tex", texture)
		material.set_shader_parameter(&"chunk_origin", Vector3(_body.chunks.origin(ci)))
		material.set_shader_parameter(&"cooling_rate", cooling_rate)
		_materials[ci] = material
		_body.set_chunk_override(ci, material)
	_needs_upload.clear()


## Drops chunks that are guaranteed cold. Returns true while anything is still hot.
func expire() -> bool:
	var fade_time := log(1.0 / COLD) / cooling_rate
	var t := now()
	for ci: int in _last_heated.keys():
		if t - _last_heated[ci] < fade_time:
			continue
		_last_heated.erase(ci)
		_peaks.erase(ci)
		_data.erase(ci)
		_textures.erase(ci)
		_materials.erase(ci)
		_body.set_chunk_override(ci, null)
	return is_hot()


## Bookkeeping after a native heat call ([melted, touched chunks, peak per chunk]). Returns melted.
func _apply_native(out: Array, t: float) -> PackedInt32Array:
	var touched: PackedInt32Array = out[1]
	var peaks: PackedFloat32Array = out[2]
	for i in touched.size():
		var ci := touched[i]
		_needs_upload[ci] = true
		_last_heated[ci] = t
		_note_peak(ci, peaks[i], t)
	return out[0]


## Records heat h written at time t in chunk ci, if it beats the chunk's current peak.
func _note_peak(ci: int, h: float, t: float) -> void:
	if h * exp(-cooling_rate * (now() - t)) > get_chunk_peak(ci):
		_peaks[ci] = Vector2(h, t)


## 1 / heat_resistance_multiplier per material slot of the body (slot 0 = default = 1).
func _inverse_resistance() -> PackedFloat32Array:
	var out := PackedFloat32Array([1.0])
	if _body.tags != null:
		for slot in range(1, _body.tags.materials.size()):
			var m := _body.tags.materials[slot]
			out.append(1.0 / maxf(m.heat_resistance_multiplier, 0.01) if m != null else 1.0)
	return out


func _take(ci: int) -> PackedFloat32Array:
	# Removing the array from the dictionary leaves one reference, so writes happen in place.
	if _data.has(ci):
		var data := _data[ci]
		_data.erase(ci)
		return data
	var fresh := PackedFloat32Array()
	fresh.resize(VoxelChunkLayout.VOLUME * 2)
	return fresh


static func _local_index(p: Vector3i) -> int:
	return VoxelChunkLayout.local_index(p) * 2
