@tool
class_name VoxelWeathering
extends Resource
## Procedural wear for flat-colour voxel models. Model with flat colours; this adds the detail.
##
## Rust starts where real rust starts, and nowhere else:
## - crevices: inside corners, gaps, recesses, where something sits on the ground (water and
##   dirt collect there),
## - seams: where two different surfaces of the model meet in the open (a door in its frame, a
##   steel strap on a wood panel). Two paints on one panel are no seam,
## - the bottom of the object,
## - a little on exposed edges.
## From there it runs downward as streaks. Noise does not create rust; it only breaks the
## sources up into irregular patches and varies their strength. Patch boundaries are dithered
## per voxel, giving a speckled, pixel-feathered edge.
## On top: chipped paint on edges, grime low down and in crevices, per-voxel shade variation,
## and bare metal inside thick parts so cuts show clean steel.
##
## What wear does depends on the material (VoxelWear, from the project's VoxelPalette): paint
## chips and rusts, bare steel rusts, copper goes green, plastic only gets dirty, glass and
## lights stay clean. The settings here say how worn the object is as a whole.
##
## weather() is a pure function of the grid, the palette, the slots' wear and the settings. Presets bake its
## results to disk in the editor (VoxelBodyPreset.bake), so the game only loads them;
## fingerprint() tells when a bake is out of date.

@export var seed := 1
## Different looks per source; spawned copies pick one at random.
@export_range(1, 16) var variants := 4

@export_group("Rust")
## Overall coverage: how strong a source must be to rust. 0 = none, 1 = everything rusts.
@export_range(0.0, 1.0) var rust_amount := 0.42
## Rust in crevices: inside corners, gaps, recesses, ground contact.
@export_range(0.0, 1.0) var crevice_bias := 0.6
## Rust along seams, where two different surfaces meet.
@export_range(0.0, 1.0) var seam_bias := 0.5
## Rust along the bottom of the object.
@export_range(0.0, 1.0) var bottom_bias := 0.5
## Rust on exposed edges and corners (paint wears through there).
@export_range(0.0, 1.0) var edge_bias := 0.2
## How far rust runs down from where it starts, in voxels.
@export_range(0.0, 40.0) var drip_length := 9.0
## How strongly drips stain: 0 none, 1 drips are as rusty as their source.
@export_range(0.0, 1.0) var streaks := 0.65
## How much noise breaks rust into patches. 0 = smooth bands along sources, 1 = very patchy.
@export_range(0.0, 1.0) var roughness := 0.7
## Size of rust patches in voxels.
@export var rust_scale := 9.0
## Isolated rust pits on clean faces.
@export_range(0.0, 1.0) var pitting := 0.15
## Width of the speckled transition at patch edges.
@export_range(0.0, 0.5) var feather := 0.12
## Dark (old) to bright (fresh) rust.
@export var rust_gradient: Gradient

@export_group("Paint wear")
## Chance that an exposed edge voxel shows bare metal.
@export_range(0.0, 1.0) var chip_amount := 0.35
@export var bare_metal := Color(0.48, 0.47, 0.45)
## Voxels with no empty neighbour are shown as bare metal, so cuts reveal clean steel.
@export var bare_interior := true

@export_group("Grime")
## Dirt in crevices and low down.
@export_range(0.0, 1.0) var grime_amount := 0.5
## Fraction of the object's height that counts as "low down".
@export_range(0.0, 1.0) var grime_height := 0.3

@export_group("Variation")
## Per-voxel brightness variation.
@export_range(0.0, 0.3) var shade_noise := 0.05
## Palette indices left untouched for every source using this weathering. Per-model indices
## (the washing machine's glass) belong on the source instead: VoxelModelSource.protected_indices.
@export var protected_indices: PackedInt32Array = PackedInt32Array()

const _SHADES := 4
const _RUST_SHADES := 8
## How far the crevice test looks from a surface, in voxels.
const _CREVICE_REACH := 3

## Bump when weather() changes what it produces, so every bake is redone.
const VERSION := 2


## The seed weather() uses for a variant.
func seed_for(variant: int) -> int:
	return seed * 7919 + variant


## Hash of everything weathering `source` depends on: this algorithm's VERSION, these settings,
## and the source's voxels, palette and how its slots wear. Equal fingerprints, equal results.
func fingerprint(source: VoxelSource) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var settings := "v%d" % VERSION
	for property in get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.usage & PROPERTY_USAGE_STORAGE:
			var value: Variant = get(property.name)
			if value is Gradient:
				value = [value.offsets, value.colors, value.interpolation_mode]
			settings += "|%s=%s" % [property.name, var_to_str(value)]
	ctx.update(settings.to_utf8_buffer())
	var grid := source.build_grid()
	ctx.update(var_to_str(grid.size).to_utf8_buffer())
	ctx.update(grid.cells)
	ctx.update(var_to_str(source.get_palette()).to_utf8_buffer())
	var used := PackedInt32Array()
	for slot in range(1, 256):
		if grid.cells.has(slot):
			used.append(slot)
	ctx.update(source.get_slot_info().describe(used).to_utf8_buffer())
	return ctx.finish().hex_encode()


## Weathers a grid. Pure function of its inputs and the given seed. slots: how each palette slot
## ages (VoxelSource.get_slot_info); without it every slot is painted steel of its own.
func weather(grid: VoxelGrid, palette: PackedColorArray, variant_seed: int,
		slots: VoxelSlotInfo = null) -> Result:
	if slots == null:
		slots = VoxelSlotInfo.new()
	var default_wear := VoxelWear.new()
	var gradient := rust_gradient if rust_gradient != null else _default_rust()
	var noise := FastNoiseLite.new()
	noise.seed = variant_seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	noise.frequency = 1.0 / maxf(rust_scale, 1.0)

	var size := grid.size
	var cells := grid.cells
	var out_cells := PackedByteArray()
	out_cells.resize(cells.size())
	var builder := _PaletteBuilder.new()
	var clean := slots.clean.duplicate()
	for i in protected_indices:
		clean[i] = 1
	var surface := slots.surface
	var height := float(maxi(size.y - 1, 1))
	var stride_y := grid.stride_y
	var stride_z := grid.stride_z
	var threshold := 1.0 - rust_amount
	var drip_keep := exp(-1.0 / maxf(drip_length, 0.01)) if drip_length > 0.0 else 0.0
	# Rust strength flowing down each voxel from the ones above it.
	var drip := PackedFloat32Array()
	drip.resize(cells.size())

	# Top to bottom, so each voxel knows what runs down onto it.
	for y in range(size.y - 1, -1, -1):
		var h := float(y) / height
		var low := 1.0 - smoothstep(0.0, maxf(grime_height, 0.01), h)
		for z in size.z:
			for x in size.x:
				var idx := x + y * stride_y + z * stride_z
				var src := cells[idx]
				if src == 0:
					continue
				if clean[src] == 1:
					out_cells[idx] = builder.index_of("p%d" % src, _color(palette, src))
					continue
				var wear: VoxelWear = slots.wears[src] if slots.wears[src] != null else default_wear
				var open_mask := _open_mask(cells, size, stride_y, stride_z, x, y, z, idx)
				var shade := clampi(int(_hash(x, y, z, variant_seed + 202) * _SHADES), 0, _SHADES - 1)
				if open_mask == 0:
					if bare_interior and wear.painted:
						out_cells[idx] = builder.index_of("m%d:0" % shade, _shaded(bare_metal, shade))
					else:
						out_cells[idx] = builder.index_of("c%d:%d:0" % [src, shade], _shaded(_color(palette, src), shade))
					continue

				var hash_a := _hash(x, y, z, variant_seed)
				var hash_b := _hash(x, y, z, variant_seed + 101)
				var edge := _edge_factor(cells, size, stride_y, stride_z, x, y, z, idx)
				var crevice := _crevice(cells, size, stride_y, stride_z, x, y, z, open_mask)
				var seam := _seam(cells, size, stride_y, stride_z, x, y, z, idx, surface, open_mask)

				# Where rust starts. Noise only modulates it.
				var source_strength := minf(crevice * crevice_bias * 1.6 + seam * seam_bias * 1.2 \
						+ low * low * bottom_bias * 1.2 + edge * edge_bias, 1.0)
				# Capped above, so noise can always break a source into patches.
				# Macro zone (16-24 voxels): keeps large panels from looking striped
				var macro := noise.get_noise_3d(x * 0.5, y * 0.5, z * 0.5) * 0.5 + 0.5
				# Micro detail (6-8 voxels): gives small props irregular breakup
				var micro := noise.get_noise_3d(x * 1.4 + 37.0, y * 1.4, z * 1.4 - 19.0) * 0.5 + 0.5
				var combined := macro * 0.65 + micro * 0.35
				var patch := smoothstep(0.44, 0.76, combined)
				var corrosion := source_strength * patch
				var rust := corrosion * wear.rust
				if hash_b < pitting * 0.015 and wear.rust > 0.0:
					rust = maxf(rust, 1.0)

				# Rust running down from above. Each column drips a little differently.
				var from_above := 0.0
				if y + 1 < size.y and cells[idx + stride_y] != 0:
					var column := 0.8 + 0.2 * _hash(x, 0, z, variant_seed + 303)
					from_above = drip[idx + stride_y] * drip_keep * column
				drip[idx] = maxf(rust, from_above)
				var stain := from_above * streaks * wear.stain
				# Rust water only eats into what can rust; on anything else it leaves a stain.
				var value := maxf(rust, stain if wear.rust > 0.0 else 0.0)
				value += (hash_a - 0.5) * feather * 2.0

				var grime := (low * 0.8 + crevice * 0.9) * grime_amount + from_above * streaks * 0.35
				grime = grime * wear.grime + (hash_b - 0.5) * 0.12
				var grime_level := 2 if grime > 0.7 else (1 if grime > 0.4 else 0)

				if value > threshold and wear.rust > 0.0:
					var depth := clampf((value - threshold) * 2.0, 0.0, 1.0)
					var rust_shade := clampi(int((1.0 - depth) * (_RUST_SHADES - 1) + (hash_b - 0.5) * 2.5), 0, _RUST_SHADES - 1)
					out_cells[idx] = builder.index_of("r%d:%d" % [rust_shade, grime_level],
							_grimed(gradient.sample(float(rust_shade) / (_RUST_SHADES - 1)), grime_level))
				elif wear.painted and edge > 0.5 and hash_b < chip_amount * edge:
					out_cells[idx] = builder.index_of("m%d:%d" % [shade, grime_level], _grimed(_shaded(bare_metal, shade), grime_level))
				elif corrosion * wear.patina + (hash_a - 0.5) * feather > 0.16:
					# Corrosion that isn't rust: green copper, white zinc.
					var strong := 1 if corrosion * wear.patina > 0.3 else 0
					var tarnished := _color(palette, src).lerp(wear.patina_color, 0.65 if strong == 1 else 0.35)
					out_cells[idx] = builder.index_of("t%d:%d:%d" % [src, strong, grime_level], _grimed(tarnished, grime_level))
				elif stain + (hash_a - 0.5) * feather * 2.0 > threshold * 0.45:
					# Rust-coloured stain running down from a rust source, below the rust itself.
					var tint := clampi(int(stain / threshold * 3.0), 1, 2)
					var stained := _shaded(_color(palette, src), shade).lerp(gradient.sample(0.7), 0.22 * tint)
					out_cells[idx] = builder.index_of("s%d:%d:%d:%d" % [src, shade, tint, grime_level], _grimed(stained, grime_level))
				else:
					out_cells[idx] = builder.index_of("c%d:%d:%d" % [src, shade, grime_level],
							_grimed(_shaded(_color(palette, src), shade), grime_level))

	var result := VoxelGrid.new(size)
	result.cells = out_cells
	return Result.new(result, builder.palette)


## Bit per open side: 1 -x, 2 +x, 4 -y, 8 +y, 16 -z, 32 +z. The ground below counts as closed.
static func _open_mask(cells: PackedByteArray, size: Vector3i, stride_y: int, stride_z: int,
		x: int, y: int, z: int, idx: int) -> int:
	var mask := 0
	if x == 0 or cells[idx - 1] == 0:
		mask |= 1
	if x == size.x - 1 or cells[idx + 1] == 0:
		mask |= 2
	if y > 0 and cells[idx - stride_y] == 0:
		mask |= 4
	if y == size.y - 1 or cells[idx + stride_y] == 0:
		mask |= 8
	if z == 0 or cells[idx - stride_z] == 0:
		mask |= 16
	if z == size.z - 1 or cells[idx + stride_z] == 0:
		mask |= 32
	return mask


## How enclosed the open side of a surface voxel is, 0 (open, like a flat face) to 1 (deep
## crevice). Short rays go out from each open side: straight out and tilted along both other
## axes. The more of them hit solid voxels (or the ground) close by, the deeper the crevice.
static func _crevice(cells: PackedByteArray, size: Vector3i, stride_y: int, stride_z: int,
		x: int, y: int, z: int, open_mask: int) -> float:
	var best := 0.0
	for side in 6:
		if open_mask & (1 << side) == 0:
			continue
		var axis := side >> 1
		var dir_sign := -1 if side & 1 == 0 else 1
		var d := Vector3i.ZERO
		d[axis] = dir_sign
		var t1 := Vector3i.ZERO
		t1[(axis + 1) % 3] = 1
		var t2 := Vector3i.ZERO
		t2[(axis + 2) % 3] = 1
		var hits := 0.0
		for ray: Vector3i in [d, d + t1, d - t1, d + t2, d - t2]:
			for step in range(1, _CREVICE_REACH + 1):
				var p := Vector3i(x, y, z) + ray * step
				if p.y < 0:
					hits += 1.0 / step
					break
				if p.x < 0 or p.z < 0 or p.x >= size.x or p.y >= size.y or p.z >= size.z:
					break
				if cells[p.x + p.y * stride_y + p.z * stride_z] != 0:
					hits += 1.0 / step
					break
		# Straight-out hits mean a gap in front of the surface; tilted ones an inside corner.
		best = maxf(best, hits / 3.0)
	return clampf(best, 0.0, 1.0)


## 1 if a seam runs along this voxel: a neighbour of another surface that is open on the same
## side, so the joint shows. What lies behind a thin panel is no seam.
static func _seam(cells: PackedByteArray, size: Vector3i, stride_y: int, stride_z: int,
		x: int, y: int, z: int, idx: int, surface: PackedInt32Array, open_mask: int) -> float:
	var own := surface[cells[idx]]
	for side in 6:
		var n := idx
		var nx := x
		var ny := y
		var nz := z
		match side:
			0:
				nx -= 1
				n -= 1
			1:
				nx += 1
				n += 1
			2:
				ny -= 1
				n -= stride_y
			3:
				ny += 1
				n += stride_y
			4:
				nz -= 1
				n -= stride_z
			5:
				nz += 1
				n += stride_z
		if nx < 0 or ny < 0 or nz < 0 or nx >= size.x or ny >= size.y or nz >= size.z:
			continue
		if cells[n] == 0 or surface[cells[n]] == own:
			continue
		if open_mask & _open_mask(cells, size, stride_y, stride_z, nx, ny, nz, n) != 0:
			return 1.0
	return 0.0


## How much of an edge or corner this surface voxel is, 0 (flat) to 1 (sharp corner).
## Counts solid neighbours in the 3x3x3 block and compares with a flat surface of the same
## kind: a thin sheet (open on both sides of one axis) has 8 solid neighbours when flat, a
## thick wall 17. Gentle staircase curves (voxelized cylinders) stay low.
static func _edge_factor(cells: PackedByteArray, size: Vector3i, stride_y: int, stride_z: int,
		x: int, y: int, z: int, idx: int) -> float:
	var solid := 0
	for dz in range(-1, 2):
		var zz := z + dz
		if zz < 0 or zz >= size.z:
			continue
		for dy in range(-1, 2):
			var yy := y + dy
			if yy < 0 or yy >= size.y:
				continue
			for dx in range(-1, 2):
				var xx := x + dx
				if xx < 0 or xx >= size.x or (dx == 0 and dy == 0 and dz == 0):
					continue
				if cells[idx + dx + dy * stride_y + dz * stride_z] != 0:
					solid += 1
	var both_x := (x == 0 or cells[idx - 1] == 0) and (x == size.x - 1 or cells[idx + 1] == 0)
	var both_y := (y == 0 or cells[idx - stride_y] == 0) and (y == size.y - 1 or cells[idx + stride_y] == 0)
	var both_z := (z == 0 or cells[idx - stride_z] == 0) and (z == size.z - 1 or cells[idx + stride_z] == 0)
	var flat := 8.0 if (both_x or both_y or both_z) else 17.0
	return clampf((flat - float(solid)) / (flat * 0.45), 0.0, 1.0)


static func _color(palette: PackedColorArray, index: int) -> Color:
	return palette[index] if index < palette.size() else Color.MAGENTA


func _shaded(color: Color, shade: int) -> Color:
	var t := (float(shade) / (_SHADES - 1)) * 2.0 - 1.0
	return color * (1.0 + t * shade_noise)


static func _grimed(color: Color, level: int) -> Color:
	if level == 0:
		return color
	var dirt := Color(0.24, 0.17, 0.11)
	return color.lerp(dirt, 0.28 if level == 1 else 0.5) * (0.9 if level == 1 else 0.78)


static func _hash(x: int, y: int, z: int, s: int) -> float:
	var h := (x * 73856093) ^ (y * 19349663) ^ (z * 83492791) ^ (s * 2654435761)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xffff) / 65535.0


static func _default_rust() -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(0.23, 0.11, 0.06))
	g.set_color(1, Color(0.78, 0.42, 0.18))
	g.add_point(0.45, Color(0.47, 0.22, 0.1))
	return g


## Collects unique colours into a palette of at most 255 entries (index 0 = empty).
class _PaletteBuilder:
	var palette := PackedColorArray([Color(0, 0, 0, 0)])
	var _index: Dictionary[String, int] = {}

	func index_of(key: String, color: Color) -> int:
		if _index.has(key):
			return _index[key]
		if palette.size() >= 256:
			return _nearest(color)
		palette.append(color)
		_index[key] = palette.size() - 1
		return palette.size() - 1

	func _nearest(color: Color) -> int:
		var best := 1
		var best_d := INF
		for i in range(1, palette.size()):
			var c := palette[i]
			var d := Vector3(c.r - color.r, c.g - color.g, c.b - color.b).length_squared()
			if d < best_d:
				best_d = d
				best = i
		return best


## A weathered grid and its palette.
class Result:
	var grid: VoxelGrid
	var palette: PackedColorArray

	func _init(p_grid: VoxelGrid, p_palette: PackedColorArray) -> void:
		grid = p_grid
		palette = p_palette
