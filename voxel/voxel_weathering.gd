@tool
class_name VoxelWeathering
extends Resource
## Procedural wear for flat-colour voxel models: rust patches, chipped paint on edges, grime and
## rust streaks low down, and per-voxel shade variation. Model with flat colours; this adds the
## detail. Rust boundaries are dithered per voxel, giving a speckled, pixel-feathered edge.
##
## apply() returns a new grid and palette. Results are cached per source and variant, so
## spawning many copies costs one weathering pass per variant.

@export var seed := 1
## Different looks per source; spawned copies pick one at random.
@export_range(1, 16) var variants := 4

@export_group("Rust")
## Overall coverage, 0 (none) to 1 (rusted through).
@export_range(0.0, 1.0) var rust_amount := 0.38
## Size of rust patches in voxels.
@export var rust_scale := 11.0
## How much more edges and corners rust than flat faces.
@export_range(0.0, 1.0) var edge_bias := 0.6
## How much more the bottom rusts.
@export_range(0.0, 1.0) var bottom_bias := 0.45
## Width of the speckled transition at patch edges.
@export_range(0.0, 0.5) var feather := 0.09
## Dark (old) to bright (fresh) rust.
@export var rust_gradient: Gradient

@export_group("Paint wear")
## Chance that an exposed edge voxel shows bare metal.
@export_range(0.0, 1.0) var chip_amount := 0.35
@export var bare_metal := Color(0.48, 0.47, 0.45)
## Voxels with no empty neighbour are shown as bare metal, so cuts reveal clean steel.
@export var bare_interior := true

@export_group("Grime")
@export_range(0.0, 1.0) var grime_amount := 0.5
## Fraction of the object's height that gets dirty, measured from the bottom.
@export_range(0.0, 1.0) var grime_height := 0.3
## Vertical rust-tinted streaks running down the sides.
@export_range(0.0, 1.0) var streaks := 0.35

@export_group("Variation")
## Per-voxel brightness variation.
@export_range(0.0, 0.3) var shade_noise := 0.05
## Palette indices left untouched for every source using this weathering. Per-model indices
## (the washing machine's glass) belong on the source instead: VoxelModelSource.protected_indices.
@export var protected_indices: PackedInt32Array = PackedInt32Array()

const _SHADES := 4
const _GRIME_LEVELS := 3
const _RUST_SHADES := 8

var _cache: Dictionary[String, Array] = {}


## Returns [VoxelGrid, PackedColorArray] for this source. variant < 0 picks one at random.
func apply(source: VoxelSource, variant := -1) -> Array:
	if variant < 0:
		variant = randi() % variants
	var key := "%d:%d" % [source.get_instance_id(), variant]
	if not _cache.has(key):
		_cache[key] = weather(source.build_grid(), source.get_palette(), seed * 7919 + variant,
				source.get_protected_indices())
	var cached: Array = _cache[key]
	# Bodies edit their grid, so each gets its own copy.
	var copy := VoxelGrid.new((cached[0] as VoxelGrid).size)
	copy.cells = (cached[0] as VoxelGrid).cells.duplicate()
	return [copy, cached[1]]


## Weathers a grid. Pure function of its inputs and the given seed.
func weather(grid: VoxelGrid, palette: PackedColorArray, variant_seed: int,
		extra_protected := PackedInt32Array()) -> Array:
	var gradient := rust_gradient if rust_gradient != null else _default_rust()
	var noise := FastNoiseLite.new()
	noise.seed = variant_seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	noise.frequency = 1.0 / maxf(rust_scale, 1.0)
	var streak_noise := FastNoiseLite.new()
	streak_noise.seed = variant_seed + 17
	streak_noise.frequency = 0.35

	var size := grid.size
	var cells := grid.cells
	var out_cells := PackedByteArray()
	out_cells.resize(cells.size())
	var builder := _PaletteBuilder.new()
	var protected: Dictionary[int, bool] = {}
	for i in protected_indices:
		protected[i] = true
	for i in extra_protected:
		protected[i] = true
	var height := float(maxi(size.y - 1, 1))
	var stride_y := grid.stride_y
	var stride_z := grid.stride_z

	for z in size.z:
		for y in size.y:
			var h := float(y) / height
			var bottom := 1.0 - smoothstep(0.0, maxf(grime_height, 0.01), h)
			for x in size.x:
				var idx := x + y * stride_y + z * stride_z
				var src := cells[idx]
				if src == 0:
					continue
				if protected.has(src):
					out_cells[idx] = builder.index_of("p%d" % src, palette[src] if src < palette.size() else Color.MAGENTA)
					continue
				# Exposure per axis: is either side open?
				var open_x := (x == 0 or cells[idx - 1] == 0) or (x == size.x - 1 or cells[idx + 1] == 0)
				var open_y := (y == 0 or cells[idx - stride_y] == 0) or (y == size.y - 1 or cells[idx + stride_y] == 0)
				var open_z := (z == 0 or cells[idx - stride_z] == 0) or (z == size.z - 1 or cells[idx + stride_z] == 0)
				var axes := int(open_x) + int(open_y) + int(open_z)
				var hash_a := _hash(x, y, z, variant_seed)
				var hash_b := _hash(x, y, z, variant_seed + 101)
				var shade := clampi(int(_hash(x, y, z, variant_seed + 202) * _SHADES), 0, _SHADES - 1)

				if axes == 0:
					if bare_interior:
						out_cells[idx] = builder.index_of("m%d:0" % shade, _shaded(bare_metal, shade))
					else:
						out_cells[idx] = builder.index_of("c%d:%d:0" % [src, shade], _shaded(palette[src], shade))
					continue

				var edge := _edge_factor(cells, size, stride_y, stride_z, x, y, z, idx)
				var n := noise.get_noise_3d(x, y, z) * 0.5 + 0.5
				var rust := n + edge * edge_bias * 0.6 + bottom * bottom_bias * 0.5 + (rust_amount - 0.5) * 0.9
				rust += (hash_a - 0.5) * feather * 2.0
				var streak := (streak_noise.get_noise_3d(x * 1.0, y * 0.12, z * 1.0) * 0.5 + 0.5) * streaks
				var grime := bottom * grime_amount + streak * 0.6 + (hash_b - 0.5) * 0.12
				var grime_level := 2 if grime > 0.75 else (1 if grime > 0.45 else 0)

				if rust > 0.62:
					var depth := clampf((rust - 0.62) * 2.5, 0.0, 1.0)
					var rust_shade := clampi(int((1.0 - depth) * (_RUST_SHADES - 1) + (hash_b - 0.5) * 2.5), 0, _RUST_SHADES - 1)
					var key := "r%d:%d" % [rust_shade, grime_level]
					out_cells[idx] = builder.index_of(key, _grimed(gradient.sample(float(rust_shade) / (_RUST_SHADES - 1)), grime_level))
				elif edge > 0.5 and hash_b < chip_amount * edge:
					out_cells[idx] = builder.index_of("m%d:%d" % [shade, grime_level], _grimed(_shaded(bare_metal, shade), grime_level))
				else:
					var base := palette[src] if src < palette.size() else Color.MAGENTA
					out_cells[idx] = builder.index_of("c%d:%d:%d" % [src, shade, grime_level], _grimed(_shaded(base, shade), grime_level))

	var result := VoxelGrid.new(size)
	result.cells = out_cells
	return [result, builder.palette]


## How much of an edge or corner this surface voxel is, 0 (flat) to 1 (sharp corner).
## Counts solid neighbours in the 3x3x3 block and compares with a flat surface of the same
## kind: a thin sheet (open on both sides of one axis) has 8 solid neighbours when flat, a
## thick wall 17. Gentle staircase curves (voxelized cylinders) stay low.
static func _edge_factor(cells: PackedByteArray, size: Vector3i, stride_y: int, stride_z: int,
		x: int, y: int, z: int, idx: int) -> float:
	var solid := 0
	var thin := false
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
	thin = both_x or both_y or both_z
	var flat := 8.0 if thin else 17.0
	return clampf((flat - float(solid)) / (flat * 0.45), 0.0, 1.0)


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
