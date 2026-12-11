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


## Adds heat along a short flame: a capsule from `start` along `direction` (unit vector) for
## `depth` voxels, all in grid units. Heat fades with distance from the flame axis (spread) and
## gently with depth. gain is the heat added to a cold voxel on the axis at the start.
## Returns grid indices of voxels that reached melting point.
func add_heat(start: Vector3, direction: Vector3, depth: float, radius: float, spread: float, gain: float) -> PackedInt32Array:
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
	var tagged := grid.has_tags()
	var mats := grid.materials
	var inv_resist := _inverse_resistance()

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
					cur_ci = ci
					cur = _take(ci)
					_needs_upload[ci] = true
					_last_heated[ci] = t
				var li := ((x & _MASK) + ((y & _MASK) << _SHIFT) + ((z & _MASK) << (_SHIFT * 2))) * 2
				var h := cur[li] * exp(-cool * (t - cur[li + 1]))
				var w := exp(-d2 * inv_spread2) * exp(-along * DEPTH_FADE)
				if tagged:
					w *= inv_resist[mats[idx]]
				h += gain * w * (1.0 + PREHEAT_BONUS * h)
				if h >= 1.0:
					melted.append(idx)
					h = 1.0
				cur[li] = h
				cur[li + 1] = t
	if cur_ci >= 0:
		_data[cur_ci] = cur
	return melted


## Bath heating for chunk ci (see VoxelBath). base_y and y_per_voxel map grid coordinates to
## world height: world_y = base_y + dot(y_per_voxel, cell + 0.5). Adds the melted cells and the
## submerged count to `result`; does not remove anything.
func add_bath_heat(ci: int, base_y: float, y_per_voxel: Vector3, bath: VoxelBath, dt: float,
		result: VoxelBath.Result) -> void:
	var grid := _body.grid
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
	var surface_y := bath.surface_y
	var wetted := -bath.wetted_height
	var data := _take(ci)
	var touched := false

	for lz in extent.z:
		var z := origin.z + lz
		for ly in extent.y:
			var y := origin.y + ly
			var row := y * grid.stride_y + z * grid.stride_z
			var row_y := base_y + y_per_voxel.y * (float(y) + 0.5) + y_per_voxel.z * (float(z) + 0.5)
			for lx in extent.x:
				var x := origin.x + lx
				var idx := row + x
				if cells[idx] == VoxelGrid.EMPTY:
					continue
				var depth := surface_y - (row_y + y_per_voxel.x * (float(x) + 0.5))
				var li := (lx + (ly << _SHIFT) + (lz << (_SHIFT * 2))) * 2
				# The pool holds its heat: no cooling for voxels it heated a moment ago. Voxels
				# that arrive hot (fresh cuts) cool normally until the pool takes over.
				var stored := data[li]
				var elapsed := t - data[li + 1]
				var h := stored if elapsed < 1.0 else stored * exp(-cool * elapsed)
				if depth > 0.0:
					result.submerged_count += 1
					result.submerged_sum += Vector3(x, y, z)
				var slot := mats[idx] if tagged else 0
				if depth > wetted:
					h += (bath.submerged_target + bath.depth_target * maxf(depth, 0.0) - h) * sub_steps[slot]
				else:
					var target := bath.radiant_target * exp(depth / bath.radiant_falloff)
					if target > h:
						h += (target - h) * rad_steps[slot]
					else:
						h = stored * exp(-cool * elapsed)
				if h >= 1.0:
					result.melted.append(idx)
					h = 1.0
				data[li] = h
				data[li + 1] = t
				touched = true
	if touched:
		_needs_upload[ci] = true
		_last_heated[ci] = t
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


## Copies heat of voxels now belonging to `piece` (whose grid starts at lo in this grid).
func transfer_to(piece: VoxelBody, lo: Vector3i) -> void:
	var t := now()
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


## Uploads changed chunks to their textures and attaches heat materials to chunk meshes.
func flush() -> void:
	for ci: int in _needs_upload:
		if not _data.has(ci):
			continue
		var image := Image.create_from_data(_CHUNK, _CHUNK * _CHUNK, false, Image.FORMAT_RGF, _data[ci].to_byte_array())
		var texture: ImageTexture = _textures.get(ci)
		if texture == null:
			texture = ImageTexture.create_from_image(image)
			_textures[ci] = texture
			var material := ShaderMaterial.new()
			material.shader = VoxelBody.SHADER
			material.set_shader_parameter(&"has_heat", true)
			material.set_shader_parameter(&"heat_tex", texture)
			material.set_shader_parameter(&"chunk_origin", Vector3(_body.chunks.origin(ci)))
			material.set_shader_parameter(&"cooling_rate", cooling_rate)
			_materials[ci] = material
		else:
			texture.update(image)
		attach(ci, _body.get_chunk_mesh(ci))
	_needs_upload.clear()


## Called when a chunk's MeshInstance3D is created, so a hot chunk keeps glowing.
func attach(ci: int, instance: MeshInstance3D) -> void:
	if instance != null and _materials.has(ci):
		instance.material_override = _materials[ci]


## Drops chunks that are guaranteed cold. Returns true while anything is still hot.
func expire() -> bool:
	var fade_time := log(1.0 / COLD) / cooling_rate
	var t := now()
	for ci: int in _last_heated.keys():
		if t - _last_heated[ci] < fade_time:
			continue
		_last_heated.erase(ci)
		_data.erase(ci)
		_textures.erase(ci)
		_materials.erase(ci)
		var instance := _body.get_chunk_mesh(ci)
		if instance != null:
			instance.material_override = null
	return is_hot()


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
