class_name VoxelBody
extends RigidBody3D
## A rigid body made of voxels that can be cut, melted and broken apart at runtime.
##
## The grid is split into chunks (VoxelChunkLayout). Each chunk has its own mesh and collision
## (VoxelBodyCollision), and only chunks touched by an edit are rebuilt. The body origin is the
## grid's minimum corner. Colours live in textures (VoxelColors), so meshes merge by shape.
##
## Chunks are drawn in render groups to save draw calls: a body of up to
## render_group_min_chunks chunks is one mesh, bigger bodies use groups of 2 x 2 x 2 chunks. A
## group is re-joined from its chunks' cached meshes when one changes, which is cheap next to
## meshing. Hot chunks draw on their own (they need their heat material), so the torch's
## chunks never wait on a group.
##
## Edits made by the player (carve_sphere, apply_heat) update the touched chunks in the same
## call, so a cut is visible at once. Edits that can wait (apply_bath_heat) queue their chunks.
## Finding loose pieces and turning them into new bodies is background work drawn from
## VoxelBudget, a few milliseconds per physics frame; small offcuts usually still drop on the
## frame of the cut, large pieces (half a container) a few frames later.
##
## The voxel engine knows nothing about money or gameplay: bodies count their voxels per
## material and per part (see VoxelTags), and games read those counts.

signal carved(removed_count: int)
## Voxels were removed (cut, melted, blasted). cells: their grid indices; grid.materials and
## grid.parts still describe them.
signal voxels_removed(cells: PackedInt32Array)
## A loose piece was cut off this body and is now its own VoxelBody in the tree.
signal piece_detached(piece: VoxelBody)
## Emitted just before an edit (carving, heat, removal) touches this body, so whoever holds it
## in a special state (frozen inside a container) can let it go first.
signal editing
## Solid voxels changed somewhere in this box of cells (lo to hi, inclusive), however it
## happened: removed, broken or split off as a piece, or absorbed. For whoever keeps something
## worked out from the grid (a container's room for things) and wants to redo only that part.
signal shape_changed(lo: Vector3i, hi: Vector3i)
## The glowing voxels were switched on or off (set_lit).
signal lit_changed(lit: bool)

## See collision_detail.
enum CollisionDetail { SIMPLE, DETAILED }

## Every VoxelBody in the tree is in this group.
const GROUP := &"voxel_bodies"
## Loose pieces smaller than this are deleted (they become "slag") instead of simulated.
const MIN_PIECE_VOXELS := 8
## Bodies with fewer chunks than this draw as one mesh; bigger ones in groups of
## RENDER_GROUP_SIZE^3 chunks, so an edit re-joins only part of a big body.
static var render_group_min_chunks := 48
## Chunks per side of a render group on big bodies.
const RENDER_GROUP_SIZE := 2
## Seconds between checks for chunks that have cooled down completely.
const _HEAT_EXPIRE_INTERVAL := 0.5
const _NEIGHBOURS: Array[Vector3i] = [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0),
	Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]

## Moving sheets (thinner than this, in m, along one axis and at least min_sheet_width across
## the other two) get collision this thick, centred on the sheet: a 1 cm sheet otherwise sinks
## past its own middle into what it lands on (the physics engine lets bodies sink up to its
## penetration slop, 2 cm, before pushing them apart) and gets pushed further in, stuck. The
## cost: such a sheet rests up to 1.5 cm above a surface. Chips and rods keep exact collision
## (a small cut-off chip must still drop through a grating's holes).
static var min_collision_thickness := 0.04
static var min_sheet_width := 0.1

## Edge length of one voxel in meters.
@export var voxel_size := 0.03
## Kilograms per cubic meter of voxel volume.
@export var density := 7850.0
## How much heat it takes to melt a voxel, relative to the torch's reference (1 = thin sheet).
## Thick plate or solid blocks should be higher. Materials multiply it per voxel.
@export var heat_resistance := 1.0
## Collision cell size in voxels: 1 = exact, 2 or 4 = collide as if built from blocks of that
## many voxels (a block is solid if any voxel in it is). For lattices and mesh (chain-link,
## pylons): far fewer triangles and boxes, at the price of collision up to a block coarser than
## what is drawn. Rendering and cutting stay exact. Pieces keep their source's setting.
## A piece's blocks line up with its source's, and a block cut through belongs to the side
## with more of its voxels (_share_blocks): both solid, they started out overlapping and were
## shoved apart (loose shelving pieces were flung at up to 60 m/s).
@export_enum("1:1", "2:2", "4:4") var collision_cell := 1
## Collide with small holes filled: holes up to VoxelPaver.MAX_GAP cells across in grating,
## perforated sheet and mesh (see VoxelPaver). For things you stand on or set things on: a
## shelf, a catwalk, stairs collide as flat surfaces, far fewer triangles or boxes, and nothing
## catches in the holes. A small chip then rests on the grating instead of dropping through;
## holes cut wider than that stay open. Rendering and cutting are unaffected. Pieces inherit it.
@export var collision_pave := false
## How the body collides while it moves (frozen bodies always use their exact trimesh):
## SIMPLE = one simple shape, a box or the convex hull of its voxels, except while something
## asks for the exact boxes (request_detailed_collision: the player holding it, an open
## container, a piece breaking off). Aiming needs no exact boxes: tools trace voxels
## (VoxelRaycast);
## DETAILED = always the exact boxes (bodies whose shape matters as it moves).
@export var collision_detail := CollisionDetail.SIMPLE
## Indestructible bodies ignore heat and carving: torches, blasts and baths leave them whole.
## For fixtures the game can't do without (a terminal, the starting generator).
@export var indestructible := false
## Anchored bodies are frozen in place. Pieces cut from them are always dynamic.
@export var anchored := false:
	set(value):
		anchored = value
		freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		freeze = value

## Bodies whose smallest side is shorter than this (m) use continuous collision detection.
static var continuous_cd_below := 0.25
## Off: every moving body collides with its exact boxes (for comparison and tests).
static var simple_collision_enabled := true
## Seconds of exact collision one request_detailed_collision gives, unless asked for longer.
const DETAIL_HOLD := 1.0
## Seconds a new piece collides exactly before it may go simple.
const PIECE_DETAIL_HOLD := 1.5
## Spin (rad/s) a new piece takes from its source at most.
const PIECE_MAX_SPIN := 10.0
## Bodies with fewer voxels than this spin at most SMALL_MAX_SPIN (rad/s): their tiny inertia
## lets a contact correction (shape or mass change under the torch) whirl them up to Jolt's cap
## in one frame.
const SMALL_BODY_VOXELS := 200
const SMALL_MAX_SPIN := 20.0

## Set while something moves the body by hand, such as the player's grab: turns off continuous
## collision detection for small bodies (see _update_continuous_cd), and collides it exactly.
var hand_driven := false:
	set(value):
		hand_driven = value
		if grid != null:
			_update_continuous_cd()
			_update_collision_detail()

## What this body was spawned from (shared with every piece cut from it). Games keep their own
## data on it (name, value). May be null for bodies built by hand.
var preset: VoxelBodyPreset
## Anchored bodies keep every piece that touches one of these cells (grid indices), e.g. the two
## ends of a cable. Empty: the bottom layer (y = 0) anchors, as if standing on the ground.
var pinned_cells := PackedInt32Array()
var grid: VoxelGrid
## With collision_cell > 1: the block grid collision is built from (non-zero = solid), else
## null. Its cells are the voxel counts per block; call sync_coarse() before reading them.
var coarse: VoxelGrid
var palette: PackedColorArray
## What this body was spawned from, if it came from a preset variant: its first build copies
## the template's counts, meshes and boxes instead of working them out (see VoxelSpawnTemplate).
var template: VoxelSpawnTemplate
## What this body's voxels came from, also after it is cut, and for pieces (whose grid starts at
## color_offset in it): with it a body can be saved as what is missing (VoxelDelta). Null for
## bodies built by hand.
var original: VoxelSpawnTemplate
## Where the level's VoxelSpawner that made this body was (path from the level's root), or empty.
var spawner_path := NodePath()
## Goes up whenever voxels leave or come back: unchanged, the body still has the same voxels.
var revision := 0
## Colour textures (shared with copies and pieces) and where this grid starts in them.
var colors: VoxelColors
var color_offset := Vector3i.ZERO
## Materials and parts (shared with pieces cut from this body). null if the object has none.
var tags: VoxelTags
var chunks: VoxelChunkLayout
var heat: VoxelHeatField
var solid_count := 0

static var _physics_material: PhysicsMaterial

var _collision: VoxelBodyCollision
var _lod: VoxelBodyLod
var _visual: Node3D
var _render_material: ShaderMaterial
var _lit := true
## Chunks that draw on their own (all of them, or hot chunks of grouped bodies).
var _chunk_meshes: Array[MeshInstance3D] = []
## Grouped bodies: every chunk's latest mesh, the group meshes, and groups to re-join.
## Groups per axis (zero: no groups, a single-chunk body) and chunks per group per axis.
var _group_dims := Vector3i.ZERO
var _group_span := Vector3i.ONE
var _chunk_arrays: Array[Array] = []
var _group_meshes: Array[MeshInstance3D] = []
var _group_dirty: Dictionary[int, bool] = {}
## Material overrides of hot chunks (their heat material).
var _chunk_override: Dictionary[int, Material] = {}
var _chunk_counts := PackedInt32Array()
## Solid voxels per block of `coarse`, kept up to date in place (coarse.cells is synced from it:
## writing another object's packed array element by element would copy it every time).
var _coarse_counts := PackedByteArray()
## Blocks (coarse indices) left out of collision: a block cut through belongs to the side with
## more of its voxels, so a piece and its source never start out overlapping.
var _coarse_suppressed: Dictionary[int, bool] = {}
## Solid voxels per material slot and per part slot (see VoxelTags).
var _material_counts := PackedInt32Array()
var _part_counts := PackedInt32Array()
## get_part_bounds() cache and the solid_count it was made at (-1: none yet).
var _part_bounds: Dictionary[int, AABB] = {}
var _part_bounds_count := -1
## Sum of solid cell coordinates, for the center of mass.
var _sum := Vector3i.ZERO
var _tables_ready := false

# Rebuild queues (chunk index -> true).
## Chunks whose voxels changed: mesh and collision.
var _dirty: Dictionary[int, bool] = {}
## Neighbours of an edit: a face may have been exposed, but their voxels (and so their
## collision) did not change. Mesh only.
var _mesh_dirty: Dictionary[int, bool] = {}
## Chunks waiting for a rebuild within VoxelBudget (edits that don't need same-frame updates,
## like melting in a bath). Many edits to one chunk cost a single rebuild this way.
var _deferred: Dictionary[int, bool] = {}
## Chunks whose mesh is current but whose box collision still has to be rebuilt (budgeted).
var _collision_queue: Dictionary[int, bool] = {}
## Whether this body's first build reads and fills its template's collision caches (its
## collision settings match theirs; see VoxelSpawnTemplate.collision_key).
var _collision_cached := false

# Fracture: finding loose pieces and handing them over.
var _splitter := VoxelSplitter.new()
## Cells next to removals that still need a split check.
var _pending_seeds := PackedInt32Array()
# begin_edits()/end_edits(): nesting depth, whether a removal is waiting for the rebuild, and when
# the first of them started (for VoxelStats).
var _edit_depth := 0
var _edits_pending := false
var _edits_t0 := 0
## Pieces being prepared, handed over one at a time in order.
var _preparing: Array[VoxelPieceBuild] = []
## Cells removed while pieces were being prepared; the hand-over uses it to fix up the copies.
var _removed_log := PackedInt32Array()

var _heat_expire_timer := 0.0
## Until when (Time.get_ticks_msec()) exact collision was asked for.
var _detail_until := 0
## True during the first build of a body spawned from a template (its grid is still the
## template's), so chunk meshes and boxes come from the template.
var _building_from_template := false
var _built_once := false


func _init() -> void:
	heat = VoxelHeatField.new(self)
	_collision = VoxelBodyCollision.new(self)
	_lod = VoxelBodyLod.new(self)


## Call before adding the body to the tree. p_tags: materials and parts, if the grid has them.
## p_colors: textures of this grid's colours if they exist already (shared between copies);
## built from the grid otherwise.
func setup(p_grid: VoxelGrid, p_palette: PackedColorArray, p_tags: VoxelTags = null,
		p_colors: VoxelColors = null) -> void:
	grid = p_grid
	palette = p_palette
	tags = p_tags if p_grid.has_tags() else null
	colors = p_colors


func _ready() -> void:
	add_to_group(GROUP)
	if grid == null:
		push_error("VoxelBody '%s' has no grid; call setup() before adding it to the tree." % name)
		return
	_ensure_visual()
	if not _tables_ready:
		_init_tables()
		# The block counts depend on collision_cell, which a copy may set differently.
		var coarse_fits := coarse == null or template != null and template.coarse_counts.size() == coarse.get_volume()
		if template != null and template.counted and coarse_fits:
			_copy_counts()
		else:
			_count_cells()
			if template != null and not template.counted:
				_store_counts()
		mark_all_dirty()
		_building_from_template = template != null
	if not _built_once:
		_collision_cached = template != null and template.collision_key in [-1, collision_key()]
		if _collision_cached:
			template.collision_key = collision_key()
		var paved := _collision.init_paving(template.paved_cells if _collision_cached else PackedByteArray())
		if _collision_cached:
			template.paved_cells = paved
	_rebuild_dirty_chunks()
	_building_from_template = false
	_built_once = true
	_lod.add_impostor()
	_update_mass()
	if physics_material_override == null:
		physics_material_override = _default_physics_material()
	if heat.is_hot():
		heat.flush()
	set_process(heat.is_hot())
	sleeping_state_changed.connect(_on_sleeping_state_changed)


func _process(delta: float) -> void:
	VoxelHeatField.push_time()
	_heat_expire_timer += delta
	if _heat_expire_timer >= _HEAT_EXPIRE_INTERVAL:
		_heat_expire_timer = 0.0
		var pt := VoxelProfile.begin()
		var hot := heat.expire()
		VoxelProfile.end(&"heat.expire", pt)
		if not hot:
			set_process(false)


## Runs only while there is something to do (see request_work): a yard holds hundreds of bodies,
## and asking each of them every step cost more than the physics of the sleeping pile itself.
func _physics_process(_delta: float) -> void:
	if solid_count < SMALL_BODY_VOXELS and not freeze and not sleeping \
			and angular_velocity.length_squared() > SMALL_MAX_SPIN * SMALL_MAX_SPIN:
		angular_velocity = angular_velocity.limit_length(SMALL_MAX_SPIN)
	if _detail_until > 0 and Time.get_ticks_msec() >= _detail_until:
		_detail_until = 0
		_update_collision_detail()
	var pt := VoxelProfile.begin()
	if not _deferred.is_empty() or not _collision_queue.is_empty():
		_rebuild_deferred()
		VoxelProfile.end(&"deferred", pt)
	if _collision.is_flush_pending():
		pt = VoxelProfile.begin()
		_collision.flush()
		VoxelProfile.end(&"collision.simple", pt)
	if _has_split_work():
		pt = VoxelProfile.begin()
		_process_split_work()
		VoxelProfile.end(&"split", pt)
	if not _has_work():
		set_physics_process(false)


## Wakes the per-step work (rebuilds, split checks, collision detail). Everything that queues some
## calls this; the body goes idle again by itself once the queues are empty.
func request_work() -> void:
	set_physics_process(true)


func _has_work() -> bool:
	# A small body's spin is capped for as long as it moves.
	return solid_count < SMALL_BODY_VOXELS and not sleeping \
			or _detail_until > 0 or not _deferred.is_empty() or not _collision_queue.is_empty() \
			or _collision.is_flush_pending() or _has_split_work()


func _on_sleeping_state_changed() -> void:
	if not sleeping and solid_count < SMALL_BODY_VOXELS:
		request_work()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		# Pieces still being built live outside the tree; free them with their source.
		for piece in _preparing:
			if piece.body != null and not piece.body.is_inside_tree():
				piece.body.free()


#region Editing

## Removes every voxel whose center lies inside the sphere. Returns how many were removed.
func carve_sphere(world_center: Vector3, radius: float) -> int:
	var local := to_local(world_center)
	return carve_spheres([Vector4(local.x, local.y, local.z, radius)])


## Removes every voxel whose centre lies inside any of the spheres (xyz: centre in the body's own
## space, w: radius, in meters), as one edit. Returns how many were removed.
func carve_spheres(spheres: PackedVector4Array) -> int:
	if grid == null or indestructible or spheres.is_empty():
		return 0
	editing.emit()
	var t0 := Time.get_ticks_usec()
	var in_voxels := PackedVector4Array()
	for sphere in spheres:
		in_voxels.append(sphere / voxel_size)
	var removed := VoxelShatter.cells_in_spheres(grid.cells, grid.size, in_voxels)
	if not removed.is_empty():
		_remove_cells(removed, t0, true)
	return removed.size()


## Breaks up what is brittle (VoxelMaterial.brittle) within `radius` of a point in the body's own
## space (m) into at most `most` chunks, about `spacing` across near the point and bigger further
## out. They come off over the next frames, within VoxelBudget. Returns how many there will be.
func shatter(center: Vector3, radius: float, spacing: float, most: int, rng: RandomNumberGenerator) -> int:
	if grid == null or indestructible or tags == null or is_fracturing():
		return 0
	var brittle := PackedByteArray()
	brittle.resize(256)
	var any := false
	for slot in tags.materials.size():
		var material := tags.materials[slot]
		if material != null and material.brittle and get_material_count(slot) > 0:
			brittle[slot] = 1
			any = true
	if not any or not grid.has_tags():
		return 0
	var middle := center / voxel_size
	var sites := VoxelShatter.pick_sites(grid, brittle, middle, radius / voxel_size, spacing / voxel_size, most, rng)
	if sites.is_empty():
		return 0
	editing.emit()
	var broken := VoxelShatter.chunks_of(grid.cells, grid.size, grid.materials, brittle, middle, radius / voxel_size, sites)
	# What is left may hang together no longer. Checked once the chunks are off (see _process_split_work).
	_pending_seeds.append_array(broken.pop_back())
	for cells: PackedInt32Array in broken:
		var chunk := VoxelPieceBuild.new(cells)
		chunk.is_chunk = true
		_preparing.append(chunk)
	if not freeze:
		sleeping = false
	request_work()
	return _preparing.size()


## Heats along a flame entering at world_point, heading along world_direction, reaching
## `depth` meters in. gain_per_second is the heat a cold voxel on the flame axis gains per
## second (1 = melting); heat_resistance divides it. radius and spread are in voxels.
## Voxels that reach melting point are removed. Returns their grid indices; grid.materials and
## grid.parts still describe them.
## part_heat: heat multiplier per part slot (grid.parts values; 256 entries, empty = 1 for all),
## for a tool that heats salvage less than what surrounds it. See part_heat_scale().
func apply_heat(world_point: Vector3, world_direction: Vector3, depth: float, gain_per_second: float,
		delta: float, radius := 2.0, spread := 1.0, part_heat := PackedFloat32Array()) -> PackedInt32Array:
	if grid == null or indestructible or gain_per_second <= 0.0:
		return PackedInt32Array()
	editing.emit()
	var t0 := Time.get_ticks_usec()
	var start := to_local(world_point) / voxel_size
	var direction := (global_basis.inverse() * world_direction).normalized()
	var pt := VoxelProfile.begin()
	var melted := heat.add_heat(start, direction, depth / voxel_size, radius, spread,
			gain_per_second * delta / heat_resistance, part_heat)
	VoxelProfile.end(&"heat.add", pt)
	pt = VoxelProfile.begin()
	heat.flush()
	VoxelProfile.end(&"heat.flush", pt)
	set_process(true)
	if not melted.is_empty():
		_remove_cells(melted, t0, true)
	return melted


## A part_heat array for apply_heat: `scale` for the given part slots, 1 for the rest.
static func part_heat_scale(slots: PackedInt32Array, scale: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(256)
	out.fill(1.0)
	for slot in slots:
		if slot >= 0 and slot < 256:
			out[slot] = scale
	return out


## Heats every voxel within radius (meters) of a world point: `amount` at the center, fading to
## nothing at the edge, divided by heat_resistance. For blasts and fires. Voxels that reach
## melting point are removed; returns their grid indices. immediate off: their rebuild is queued
## within VoxelBudget rather than done now, for fires that melt a little all the time.
func apply_heat_sphere(world_center: Vector3, radius: float, amount: float, immediate := true) -> PackedInt32Array:
	if grid == null or indestructible or amount <= 0.0:
		return PackedInt32Array()
	editing.emit()
	var t0 := Time.get_ticks_usec()
	var pt := VoxelProfile.begin()
	var melted := heat.add_heat_sphere(to_local(world_center) / voxel_size, radius / voxel_size,
			amount / heat_resistance)
	VoxelProfile.end(&"heat.add", pt)
	pt = VoxelProfile.begin()
	heat.flush()
	VoxelProfile.end(&"heat.flush", pt)
	set_process(true)
	if not melted.is_empty():
		_remove_cells(melted, t0, immediate)
	return melted


## Heats chunk ci in a liquid bath (see VoxelBath) for dt seconds. Melted voxels are removed;
## their rebuild is queued within VoxelBudget rather than done now.
func apply_bath_heat(ci: int, bath: VoxelBath, dt: float) -> VoxelBath.Result:
	var result := VoxelBath.Result.new()
	if grid == null or indestructible or ci >= _chunk_counts.size() or _chunk_counts[ci] == 0:
		return result
	editing.emit()
	var t0 := Time.get_ticks_usec()
	var y_per_voxel := Vector3(global_basis.x.y, global_basis.y.y, global_basis.z.y) * voxel_size
	heat.add_bath_heat(ci, global_position.y, y_per_voxel, bath, dt, result)
	heat.flush()
	set_process(true)
	if not result.melted.is_empty():
		_remove_cells(result.melted, t0, false)
	return result

#endregion


#region Queries

## Name to show the player.
func get_display_name() -> String:
	return preset.display_name if preset != null else String(name)


## Mass of a single voxel in kilograms.
func get_voxel_mass() -> float:
	return voxel_size * voxel_size * voxel_size * density


## Size of the grid in meters.
func get_extent() -> Vector3:
	return Vector3(grid.size) * voxel_size


## Solid voxels of material slot `slot` (see VoxelTags; slot 0 is the default material).
func get_material_count(slot: int) -> int:
	if tags == null:
		return solid_count if slot == 0 else 0
	return _material_counts[slot]


## Solid voxels of part slot `slot` (slot 0: voxels that belong to no part).
func get_part_count(slot: int) -> int:
	if tags == null:
		return solid_count if slot == 0 else 0
	return _part_counts[slot]


## Fraction of the part's original voxels still in this body (0 if none).
func get_part_integrity(slot: int) -> float:
	if tags == null or slot <= 0 or slot >= tags.parts.size() or tags.part_original[slot] == 0:
		return 0.0
	return float(_part_counts[slot]) / float(tags.part_original[slot])


## Where each part's voxels are, as boxes in the body's local space (meters), keyed by part
## slot; only parts that still have voxels. Worked out on first use and kept until the body
## changes (for a scanner showing parts inside things).
func get_part_bounds() -> Dictionary[int, AABB]:
	if _part_bounds_count == solid_count:
		return _part_bounds
	_part_bounds_count = solid_count
	_part_bounds = {}
	if tags == null or grid == null or grid.parts.is_empty():
		return _part_bounds
	var low: Dictionary[int, Vector3i] = {}
	var high: Dictionary[int, Vector3i] = {}
	var parts := grid.parts
	var cells := grid.cells
	for i in parts.size():
		var slot := parts[i]
		if slot == 0 or cells[i] == VoxelGrid.EMPTY:
			continue
		var p := grid.position_of(i)
		if low.has(slot):
			low[slot] = low[slot].min(p)
			high[slot] = high[slot].max(p)
		else:
			low[slot] = p
			high[slot] = p
	for slot in low:
		_part_bounds[slot] = AABB(Vector3(low[slot]) * voxel_size, Vector3(high[slot] - low[slot] + Vector3i.ONE) * voxel_size)
	return _part_bounds


## Indices of chunks that still hold voxels.
func get_solid_chunks() -> PackedInt32Array:
	var result := PackedInt32Array()
	for ci in _chunk_counts.size():
		if _chunk_counts[ci] > 0:
			result.append(ci)
	return result


## Count of solid cells in chunk ci.
## Solid voxels per chunk (shared: read only).
func get_chunk_counts() -> PackedInt32Array:
	return _chunk_counts


func get_chunk_count(ci: int) -> int:
	return _chunk_counts[ci]


## The material every chunk draws with (heat materials start from a copy of it).
func get_render_material() -> ShaderMaterial:
	return _render_material if _lit or colors == null else colors.material_for(color_offset, false)


## Whether its glowing voxels (VoxelPaletteGroup.glow) are on.
func is_lit() -> bool:
	return _lit


## Switches the glowing voxels on or off: a machine's lights with its power.
func set_lit(value: bool) -> void:
	if value == _lit:
		return
	_lit = value
	if colors != null and colors.has_glow and _visual != null:
		for ci in _chunk_meshes.size():
			if _chunk_meshes[ci] != null:
				_chunk_meshes[ci].material_override = _override_for(ci)
		for instance in _group_meshes:
			if instance != null:
				instance.material_override = _override_for(-1)
	lit_changed.emit(value)


## What a chunk draws with instead of its mesh's own (lit) material: its heat material, or the
## unlit one while the lights are off. -1: a render group.
func _override_for(ci: int) -> Material:
	if _chunk_override.has(ci):
		return _chunk_override[ci]
	if _lit or colors == null or not colors.has_glow:
		return null
	return colors.material_for(color_offset, false)


## Draws chunk ci with this material instead (a hot chunk's heat material), or normally again
## with null. Grouped bodies take the chunk out of its group meanwhile.
func set_chunk_override(ci: int, material: Material) -> void:
	if material != null:
		_chunk_override[ci] = material
	else:
		_chunk_override.erase(ci)
	if _group_dims == Vector3i.ZERO:
		var instance := _chunk_meshes[ci]
		if instance != null:
			instance.material_override = _override_for(ci)
		return
	_show_chunk(ci)
	_group_dirty[_group_of(ci)] = true
	_flush_groups()


## Distances at which a small body swaps to a box and disappears (zero for large bodies).
func get_lod_ranges() -> Vector2:
	return _lod.get_ranges()


## Mesh instances drawing this body (chunks and render groups).
func get_mesh_instances() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for instance in _chunk_meshes + _group_meshes:
		if instance != null:
			out.append(instance)
	return out


## Grid index of the solid cell at a world point, or -1.
func cell_at(world_point: Vector3) -> int:
	var p := Vector3i((to_local(world_point) / voxel_size).floor())
	if not grid.is_inside(p):
		return -1
	var idx := grid.index_of(p)
	return idx if grid.cells[idx] != VoxelGrid.EMPTY else -1


## Whether solid cells a and b (grid indices) are joined through solid cells of this body.
## Flood fill; fine for thin things like cables, slow on large solid bodies.
func cells_connected(a: int, b: int) -> bool:
	var cells := grid.cells
	if a < 0 or b < 0 or cells[a] == VoxelGrid.EMPTY or cells[b] == VoxelGrid.EMPTY:
		return false
	if a == b:
		return true
	var seen: Dictionary[int, bool] = {a: true}
	var queue := PackedInt32Array([a])
	var head := 0
	while head < queue.size():
		var p := grid.position_of(queue[head])
		head += 1
		for offset in _NEIGHBOURS:
			var q := p + offset
			if not grid.is_inside(q):
				continue
			var qi := grid.index_of(q)
			if cells[qi] == VoxelGrid.EMPTY or seen.has(qi):
				continue
			if qi == b:
				return true
			seen[qi] = true
			queue.append(qi)
	return false


## Moves the given cells (grid indices) into a new body right away, even if they are still
## attached, and returns it (null if none are solid). For pulling a hinged door out of its
## cabinet when the object spawns; normal cutting uses the background fracture instead.
func split_off(indices: PackedInt32Array) -> VoxelBody:
	var solid := PackedInt32Array()
	for idx in indices:
		if grid.cells[idx] != VoxelGrid.EMPTY:
			solid.append(idx)
	if solid.is_empty() or not is_inside_tree():
		return null
	var piece := VoxelPieceBuild.new(solid)
	while not piece.step(self, Time.get_ticks_usec() + 1000000):
		pass
	if piece.is_slag:
		# Too small to be its own body (see MIN_PIECE_VOXELS); nothing to hand back.
		return null
	var body := piece.body
	_commit_piece(piece, false)
	# Taken apart, not cut loose: its lights stay as they were.
	body.set_lit(_lit)
	_rebuild_dirty_chunks()
	_after_shrink()
	# The cells were never cut loose: pieces search for splits from what was removed, which is
	# nothing here, so the two parts stay exactly as they were.
	return body


## Removes the given cells (grid indices) now, as a cut would, but without heat or effects:
## for set-up and scripted removal (an empty socket at spawn). Returns how many were solid.
func remove_cells(indices: PackedInt32Array) -> int:
	if grid == null:
		return 0
	var solid := PackedInt32Array()
	for idx in indices:
		if grid.cells[idx] != VoxelGrid.EMPTY:
			solid.append(idx)
	if not solid.is_empty():
		editing.emit()
		_remove_cells(solid, Time.get_ticks_usec(), true)
	return solid.size()


## Takes voxels out without treating it as damage: nothing breaks off, nobody is told but
## shape_changed. For parts something else draws from now on (VoxelMovingPart), and for leaving
## out what is yet to be built (Restoration). Returns how many there were.
func lift_cells(indices: PackedInt32Array) -> int:
	if grid == null:
		return 0
	var solid := _cells_where(indices, true)
	if solid.is_empty():
		return 0
	_clear_cells(solid)
	if solid.size() * 4 > solid_count and coarse == null and not _collision.is_paving():
		# A good part of the body: counting what is left is quicker than taking off each one.
		_recount()
	else:
		_apply_removed(solid)
	_rebuild_dirty_chunks()
	_update_mass()
	_announce_shape(solid)
	return solid.size()


## Starts the counts over from the grid, and marks every chunk that had or has something.
func _recount() -> void:
	revision += 1
	mark_all_dirty()
	_chunk_counts.fill(0)
	_material_counts.fill(0)
	_part_counts.fill(0)
	_sum = Vector3i.ZERO
	solid_count = 0
	_count_cells()


## Puts voxels back as they were in `original` (grid indices; those still there are skipped),
## glowing at `heat_level` (0 cold .. 1 melting) and cooling from there. Repairs, and things
## built in place. Returns how many came back; none while the body is breaking up.
func restore_cells(indices: PackedInt32Array, heat_level := 0.0) -> int:
	if grid == null or original == null or color_offset != Vector3i.ZERO \
			or grid.size != original.grid.size or is_fracturing():
		return 0
	var from := original.grid
	var missing := _cells_where(indices, false)
	var cells := grid.cells
	var tagged := grid.has_tags()
	var restored := PackedInt32Array()
	for idx in missing:
		if from.cells[idx] == VoxelGrid.EMPTY:
			continue
		cells[idx] = from.cells[idx]
		restored.append(idx)
		var p := grid.position_of(idx)
		count_cell(p, grid.materials[idx] if tagged else 0, grid.parts[idx] if tagged else 0)
		chunks.add_chunks_around(p, _mesh_dirty)
		_dirty[chunks.index_of_cell(p)] = true
	if restored.is_empty():
		return 0
	grid.cells = cells
	revision += 1
	_rebuild_dirty_chunks()
	_update_mass()
	if heat_level > 0.0:
		heat.set_many(restored, heat_level)
		heat.flush()
		set_process(true)
	_announce_shape(restored)
	return restored.size()


## Those of `indices` that are solid (or empty) now.
func _cells_where(indices: PackedInt32Array, solid: bool) -> PackedInt32Array:
	var out := PackedInt32Array()
	var cells := grid.cells
	for idx in indices:
		if (cells[idx] != VoxelGrid.EMPTY) == solid:
			out.append(idx)
	return out


## Takes the voxels of `other` into this body, at `offset` in this grid (e.g. a door split off
## this body put back where it was). `other` must share this body's tags and voxel size (pieces
## cut from it do), and its colours are read from this body's textures, so only put back what
## came from here. Fails, changing nothing, when a voxel would land outside the grid or on a
## solid one. On success `other` is left as it was: free it.
func absorb(other: VoxelBody, offset: Vector3i) -> bool:
	if grid == null or other.grid == null or other.tags != tags or not is_equal_approx(other.voxel_size, voxel_size):
		return false
	var from := other.grid
	var targets := PackedInt32Array()
	var sources := PackedInt32Array()
	var cells := grid.cells
	for i in from.cells.size():
		if from.cells[i] == VoxelGrid.EMPTY:
			continue
		var p := from.position_of(i) + offset
		if not grid.is_inside(p):
			return false
		var idx := grid.index_of(p)
		if cells[idx] != VoxelGrid.EMPTY:
			return false
		targets.append(idx)
		sources.append(i)
	if targets.is_empty():
		return true
	revision += 1
	var tagged := grid.has_tags() and from.has_tags()
	var mats := grid.materials if tagged else PackedByteArray()
	var parts := grid.parts if tagged else PackedByteArray()
	for k in targets.size():
		var idx := targets[k]
		var i := sources[k]
		cells[idx] = from.cells[i]
		var material := 0
		var part := 0
		if tagged:
			material = from.materials[i]
			part = from.parts[i]
			mats[idx] = material
			parts[idx] = part
		var p := grid.position_of(idx)
		count_cell(p, material, part)
		chunks.add_chunks_around(p, _mesh_dirty)
		_dirty[chunks.index_of_cell(p)] = true
	grid.cells = cells
	if tagged:
		grid.materials = mats
		grid.parts = parts
	_rebuild_dirty_chunks()
	_update_mass()
	shape_changed.emit(offset, offset + from.size - Vector3i.ONE)
	return true


## True while loose pieces are still being searched for or prepared.
func is_fracturing() -> bool:
	return _has_split_work()


## Checks that the bookkeeping matches the grid. Returns "" when consistent, otherwise what is
## wrong. Slow; for tests and debugging.
func validate() -> String:
	var problems := PackedStringArray()
	var real := grid.count_solid()
	if real != solid_count:
		problems.append("solid_count %d, grid has %d" % [solid_count, real])
	var chunk_sum := 0
	for c in _chunk_counts:
		chunk_sum += c
		if c < 0:
			problems.append("negative chunk count")
	if chunk_sum != real:
		problems.append("chunk counts add up to %d, grid has %d" % [chunk_sum, real])
	if tags != null:
		for counts: PackedInt32Array in [_material_counts, _part_counts]:
			var total := 0
			for c in counts:
				total += c
			if total != real:
				problems.append("material or part counts add up to %d, grid has %d" % [total, real])
	return "; ".join(problems)

#endregion


#region Building (used by VoxelPieceBuild)

## A new, empty body with this body's settings, for a piece cut from it.
func create_piece_body() -> VoxelBody:
	var body := VoxelBody.new()
	body.name = "%sPiece" % name
	body.preset = preset
	body.original = original
	body.voxel_size = voxel_size
	body.density = density
	body.heat_resistance = heat_resistance
	body.collision_cell = collision_cell
	body.collision_pave = collision_pave
	body.collision_detail = collision_detail
	body.indestructible = indestructible
	body.physics_material_override = physics_material_override
	body.collision_layer = collision_layer
	body.collision_mask = collision_mask
	# A piece fits exactly where it came from: exact at first, simple once it fits (it may sit in
	# a nook its simple shape would fill, like a cut shelf between posts).
	body._detail_until = Time.get_ticks_msec() + int(PIECE_DETAIL_HOLD * 1000.0)
	return body


## Before it enters the tree: collide as the simple shape at once.
func start_simple() -> void:
	_detail_until = 0


## For pieces built over several frames before entering the tree. The piece draws its colours
## from the source's textures, at the piece's offset in them.
func begin_offline_build(p_grid: VoxelGrid, p_palette: PackedColorArray, p_tags: VoxelTags,
		p_colors: VoxelColors, p_color_offset: Vector3i) -> void:
	setup(p_grid, p_palette, p_tags, p_colors)
	color_offset = p_color_offset
	tags = p_tags
	# Cut loose: whatever fed its lights is gone (split_off switches them back on).
	_lit = false
	_init_tables()
	_ensure_visual()


## Adds one solid cell to the bookkeeping (chunk, material and part counts, center of mass).
## Does not touch the grid.
func count_cell(p: Vector3i, material_slot := 0, part_slot := 0) -> void:
	_chunk_counts[chunks.index_of_cell(p)] += 1
	_sum += p
	solid_count += 1
	if tags != null:
		_material_counts[material_slot] += 1
		_part_counts[part_slot] += 1
	if coarse != null:
		_coarse_counts[coarse.index_of(p / collision_cell)] += 1
	_collision.note_changed(p)


## Marks every chunk for a rebuild, once the grid is complete (bookkeeping counted).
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
	_flush_groups()
	return true


## Meshes chunk ci of the given grid (this body's grid, or a same-sized preview copy).
func build_chunk_arrays(view: VoxelGrid, ci: int) -> Array:
	return VoxelChunkMesher.build(view, chunks.origin(ci), chunks.extent(ci))


## Clears one cell and updates bookkeeping. For fix-ups, not bulk edits.
func clear_cell(p: Vector3i) -> void:
	var idx := grid.index_of(p)
	var cells := grid.cells
	if cells[idx] == VoxelGrid.EMPTY:
		return
	cells[idx] = VoxelGrid.EMPTY
	grid.cells = cells
	_apply_removed(PackedInt32Array([idx]))

#endregion


#region Bookkeeping

func _init_tables() -> void:
	chunks = VoxelChunkLayout.new(grid.size)
	_chunk_counts = PackedInt32Array()
	_chunk_counts.resize(chunks.count)
	_chunk_meshes.resize(chunks.count)
	_collision.resize(chunks.count)
	_collision.start_detailed(_wants_detailed_collision())
	coarse = null
	if collision_cell > 1:
		coarse = VoxelGrid.new((grid.size + Vector3i.ONE * (collision_cell - 1)) / collision_cell)
		_coarse_counts = PackedByteArray()
		_coarse_counts.resize(coarse.get_volume())
	_group_dims = Vector3i.ZERO
	if chunks.count > 1:
		_group_span = Vector3i.ONE * RENDER_GROUP_SIZE if chunks.count >= render_group_min_chunks else chunks.dims
		_group_dims = (chunks.dims + _group_span - Vector3i.ONE) / _group_span
		_chunk_arrays.resize(chunks.count)
		for ci in chunks.count:
			_chunk_arrays[ci] = []
		_group_meshes.resize(_group_dims.x * _group_dims.y * _group_dims.z)
	solid_count = 0
	_sum = Vector3i.ZERO
	if tags != null:
		_material_counts = PackedInt32Array()
		_material_counts.resize(tags.materials.size())
		_part_counts = PackedInt32Array()
		_part_counts.resize(tags.parts.size())
	_tables_ready = true


func _count_cells() -> void:
	var native := VoxelNativeBridge.get_native()
	if native != null:
		var tagged_native := tags != null
		var counts: Dictionary = native.count_cells(grid.cells, grid.size, grid.materials, grid.parts,
				_material_counts.size() if tagged_native else 0, _part_counts.size() if tagged_native else 0,
				collision_cell if coarse != null else 1)
		_chunk_counts = counts.chunk_counts
		_sum = counts.sum
		solid_count = counts.solid
		if tagged_native:
			_material_counts = counts.material_counts
			_part_counts = counts.part_counts
		if coarse != null:
			_coarse_counts = counts.coarse_counts
			sync_coarse()
		return
	var cells := grid.cells
	var tagged := tags != null
	for i in cells.size():
		if cells[i] == VoxelGrid.EMPTY:
			continue
		if tagged:
			count_cell(grid.position_of(i), grid.materials[i], grid.parts[i])
		else:
			count_cell(grid.position_of(i))


func _store_counts() -> void:
	if coarse != null:
		template.coarse_counts = _coarse_counts.duplicate()
	template.chunk_counts = _chunk_counts.duplicate()
	template.material_counts = _material_counts.duplicate()
	template.part_counts = _part_counts.duplicate()
	template.sum = _sum
	template.solid_count = solid_count
	template.counted = true


func _copy_counts() -> void:
	if coarse != null:
		_coarse_counts = template.coarse_counts.duplicate()
	_chunk_counts = template.chunk_counts.duplicate()
	_material_counts = template.material_counts.duplicate()
	_part_counts = template.part_counts.duplicate()
	_sum = template.sum
	solid_count = template.solid_count


## Clears the given cells in the grid, then runs the shared removal tail.
func _remove_cells(indices: PackedInt32Array, t0: int, immediate: bool) -> void:
	_clear_cells(indices)
	_finish_removal(indices, t0, immediate)


func _clear_cells(indices: PackedInt32Array) -> void:
	var native := VoxelNativeBridge.get_native()
	if native != null:
		grid.cells = native.cleared(grid.cells, indices)
		return
	var cells := grid.cells
	for idx in indices:
		cells[idx] = VoxelGrid.EMPTY
	grid.cells = cells


## Counts every voxel of the grid (bookkeeping starts from zero). For pieces filled in bulk.
func count_all() -> void:
	_count_cells()


## Shared tail of every removal: bookkeeping, chunk rebuilds, split work.
## immediate: rebuild the touched chunks and run split work now (player edits, so the cut is
## visible the same frame). Otherwise the chunks join the budgeted queue.
func _finish_removal(removed: PackedInt32Array, t0: int, immediate: bool) -> void:
	var pt := VoxelProfile.begin()
	_apply_removed(removed)
	VoxelProfile.end(&"remove.bookkeeping", pt)
	# Whatever held the body up may be gone; a sleeping body would hang in the air.
	if not freeze:
		sleeping = false
	if not _preparing.is_empty():
		_removed_log.append_array(removed)
	_pending_seeds.append_array(_solid_neighbours(removed))
	request_work()
	if immediate and _edit_depth > 0:
		# Inside begin_edits(): end_edits() rebuilds once for all of them.
		_edits_pending = true
		if _edits_t0 == 0:
			_edits_t0 = t0
		pt = VoxelProfile.begin()
		carved.emit(removed.size())
		voxels_removed.emit(removed)
		_announce_shape(removed)
		VoxelProfile.end(&"remove.signals", pt)
		return
	if immediate:
		var t1 := Time.get_ticks_usec()
		var timings := _rebuild_dirty_chunks(true)
		var t2 := Time.get_ticks_usec()
		VoxelProfile.end(&"remove.rebuild", t1 if VoxelProfile.enabled else 0)
		# Small splits usually finish here, so a little offcut drops on the same frame as the cut.
		pt = VoxelProfile.begin()
		_process_split_work()
		VoxelProfile.end(&"split", pt)
		VoxelStats.record_edit(t1 - t0, Time.get_ticks_usec() - t2, timings.x, timings.y, timings.z, removed.size())
	else:
		for ci: int in _dirty:
			_deferred[ci] = true
		for ci: int in _mesh_dirty:
			_deferred[ci] = true
		_dirty.clear()
		_mesh_dirty.clear()
		request_work()
	pt = VoxelProfile.begin()
	carved.emit(removed.size())
	voxels_removed.emit(removed)
	_announce_shape(removed)
	VoxelProfile.end(&"remove.signals", pt)
	_after_shrink()


## Starts a group of edits (several flames on one body in one tick): removals inside it do
## their bookkeeping and signals at once, but the chunk rebuilds, split work and mass update
## wait for end_edits(), so they run once for the lot. Calls nest.
func begin_edits() -> void:
	_edit_depth += 1


## Ends a group of edits (see begin_edits): rebuilds what they changed, once.
func end_edits() -> void:
	_edit_depth = maxi(0, _edit_depth - 1)
	if _edit_depth > 0 or not _edits_pending:
		return
	_edits_pending = false
	var t0 := _edits_t0
	_edits_t0 = 0
	var t1 := Time.get_ticks_usec()
	var timings := _rebuild_dirty_chunks(true)
	var t2 := Time.get_ticks_usec()
	VoxelProfile.end(&"remove.rebuild", t1 if VoxelProfile.enabled else 0)
	var pt := VoxelProfile.begin()
	_process_split_work()
	VoxelProfile.end(&"split", pt)
	VoxelStats.record_edit(t1 - t0, Time.get_ticks_usec() - t2, timings.x, timings.y, timings.z, 0)
	_after_shrink()


## Frees the body once it is empty, otherwise updates its mass.
func _after_shrink() -> void:
	if solid_count == 0:
		wake_neighbours()
		queue_free()
	else:
		_update_mass()


## Wakes the bodies touching this one. For when it is about to go: the physics engine leaves
## what slept on it hanging in the air.
func wake_neighbours() -> void:
	if not is_inside_tree() or grid == null:
		return
	const REACH := 0.05
	var box := BoxShape3D.new()
	box.size = get_extent() + Vector3.ONE * REACH * 2.0
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = global_transform.orthonormalized() * Transform3D(Basis.IDENTITY, get_extent() * 0.5)
	query.exclude = [get_rid()]
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 64):
		var other := hit.collider as RigidBody3D
		if other != null and not other.freeze:
			other.sleeping = false


func _apply_removed(removed: PackedInt32Array) -> void:
	revision += 1
	var tagged := tags != null
	var paving := _collision.is_paving()
	var mats := grid.materials
	var parts := grid.parts
	for idx in removed:
		var p := grid.position_of(idx)
		_chunk_counts[chunks.index_of_cell(p)] -= 1
		_sum -= p
		solid_count -= 1
		if tagged:
			_material_counts[mats[idx]] -= 1
			_part_counts[parts[idx]] -= 1
		if coarse != null:
			var block := coarse.index_of(p / collision_cell)
			_coarse_counts[block] -= 1
			if _coarse_counts[block] == 0:
				# A block emptied: its faces show in the collision of chunks it borders, not just
				# where p is on a chunk's edge (below).
				var corner := (p / collision_cell) * collision_cell
				chunks.add_chunks_around(corner, _mesh_dirty)
				chunks.add_chunks_around(corner + Vector3i.ONE * (collision_cell - 1), _mesh_dirty)
		if paving:
			_collision.note_changed(p)
		# The chunk holding p needs a full rebuild; neighbours whose faces it exposes, a mesh.
		chunks.add_chunks_around(p, _mesh_dirty)
		_dirty[chunks.index_of_cell(p)] = true


## Emits shape_changed for the bounds of these cells (grid indices), if there are any.
func _announce_shape(cells: PackedInt32Array) -> void:
	if cells.is_empty() or not shape_changed.has_connections():
		return
	var lo := Vector3i.MAX
	var hi := Vector3i.MIN
	for idx in cells:
		var p := grid.position_of(idx)
		lo = lo.min(p)
		hi = hi.max(p)
	shape_changed.emit(lo, hi)


## Points coarse.cells at the current block counts (cheap: shares the array).
## Blocks cut through (voxels on both sides) go to the side with more of them; the other leaves
## the block out of its collision. The piece's blocks line up with ours (VoxelPieceBuild.align).
## Both solid, piece and source started out overlapping by up to a block and were shoved
## apart (loose shelving pieces flew off at 60 m/s), or a sawn-off post stuck in its stump.
func _share_blocks(piece: VoxelPieceBuild) -> void:
	var body := piece.body
	if body == null or body.coarse == null or body.collision_cell != collision_cell:
		return
	var offset := piece.lo / collision_cell
	for k: int in piece.source_coarse_delta:
		var moved: int = piece.source_coarse_delta[k]
		var left := _coarse_counts[k]
		if moved <= 0 or left <= 0:
			continue
		var block := coarse.position_of(k)
		if left >= moved:
			var local := block - offset
			if body.coarse.is_inside(local):
				body.suppress_block(body.coarse.index_of(local))
		else:
			suppress_block(k)


## Leaves block k out of collision (see _share_blocks) and rebuilds the collision there.
func suppress_block(k: int) -> void:
	if coarse == null or _coarse_suppressed.has(k):
		return
	_coarse_suppressed[k] = true
	var ci := chunks.index_of_cell(coarse.position_of(k) * collision_cell)
	if is_inside_tree() and _built_once:
		queue_collision(ci)
	else:
		_dirty[ci] = true


## Leaves these blocks out of collision (get_suppressed_blocks() of a saved piece). Call before
## adding the body to the tree.
func set_suppressed_blocks(blocks: PackedInt32Array) -> void:
	for k in blocks:
		_coarse_suppressed[k] = true


## Searches the whole body for loose parts, as after a cut. For a body rebuilt from a save made
## while something was still coming off it.
func search_for_splits() -> void:
	var seeds := PackedInt32Array()
	for i in grid.cells.size():
		if grid.cells[i] != VoxelGrid.EMPTY:
			seeds.append(i)
	_pending_seeds = seeds
	request_work()


## Blocks left out of collision (read only).
func get_suppressed_blocks() -> Dictionary[int, bool]:
	return _coarse_suppressed


func sync_coarse() -> void:
	if coarse != null:
		coarse.cells = _coarse_counts


func _solid_neighbours(removed: PackedInt32Array) -> PackedInt32Array:
	var native := VoxelNativeBridge.get_native()
	if native != null:
		return native.solid_neighbours(grid.cells, grid.size, removed)
	var seeds := PackedInt32Array()
	var cells := grid.cells
	for idx in removed:
		var p := grid.position_of(idx)
		for offset in _NEIGHBOURS:
			var q := p + offset
			if grid.is_inside(q):
				var qi := grid.index_of(q)
				if cells[qi] != VoxelGrid.EMPTY:
					seeds.append(qi)
	return seeds


## Asks for exact collision for `seconds` (from now; a longer earlier request stands), e.g. while
## the player aims at the body. Takes effect at once.
## The first solid voxel along the segment from -> to (world space): {position (on the voxel's
## face), normal (world), cell}, or empty. Sees the voxels whatever the body collides as; for
## tools, through VoxelRaycast.cast.
func raycast_voxels(from: Vector3, to: Vector3) -> Dictionary:
	if grid == null:
		return {}
	var to_local := global_transform.affine_inverse()
	var a := to_local * from / voxel_size
	var b := to_local * to / voxel_size
	var hit := VoxelRaycast.trace_grid(grid, a, b)
	if hit.is_empty():
		return {}
	var t: float = hit.t
	return {
		"position": from.lerp(to, t),
		"normal": (global_basis * (hit.normal as Vector3)).normalized(),
		"cell": hit.cell,
	}


## Whether any solid voxel lies within `radius` of `point` (world space).
func has_solid_near(point: Vector3, radius: float) -> bool:
	if grid == null:
		return false
	var centre := global_transform.affine_inverse() * point / voxel_size
	var r := radius / voxel_size
	var lo := Vector3i((centre - Vector3.ONE * r).floor()).max(Vector3i.ZERO)
	var hi := Vector3i((centre + Vector3.ONE * r).ceil()).min(grid.size)
	var r2 := (r + 0.5) * (r + 0.5)
	for z in range(lo.z, hi.z):
		for y in range(lo.y, hi.y):
			for x in range(lo.x, hi.x):
				var p := Vector3i(x, y, z)
				if (Vector3(p) + Vector3.ONE * 0.5).distance_squared_to(centre) <= r2 \
						and grid.get_cell(p) != VoxelGrid.EMPTY:
					return true
	return false


func request_detailed_collision(seconds := DETAIL_HOLD) -> void:
	_detail_until = maxi(_detail_until, Time.get_ticks_msec() + int(seconds * 1000.0))
	request_work()
	_update_collision_detail()


## Whether the body collides with its exact boxes now (frozen bodies: always exact).
func is_collision_detailed() -> bool:
	return _collision == null or _collision.is_detailed() or anchored


func _wants_detailed_collision() -> bool:
	# Anchored bodies collide as their trimesh (exact) anyway.
	return not simple_collision_enabled or collision_detail == CollisionDetail.DETAILED or anchored \
			or hand_driven or _detail_until > 0


func _update_collision_detail() -> void:
	if _collision == null or grid == null:
		return
	var detailed := _wants_detailed_collision()
	if not detailed and _collision.is_detailed() and not _collision.simple_fits():
		# The simple shape would push into a neighbour (or out of a nook): stay exact, try later.
		_detail_until = Time.get_ticks_msec() + int(DETAIL_HOLD * 500.0)
		request_work()
		return
	_collision.set_detailed(detailed)


func _update_mass() -> void:
	mass = maxf(solid_count * get_voxel_mass(), 0.05)
	_update_continuous_cd()


## Small things move far relative to their size in one step and can sink into or pass through
## thin walls (cans rattling in a chest, chips flying off a blast): sweep them. Not while
## something drives the body by hand (a held object pulled out of a tight spot must slide
## along edges, which sweeping stops).
func _update_continuous_cd() -> void:
	var extent := get_extent()
	continuous_cd = not hand_driven and minf(extent.x, minf(extent.y, extent.z)) < continuous_cd_below
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = (Vector3(_sum) / float(solid_count) + Vector3.ONE * 0.5) * voxel_size

#endregion


#region Rebuilding chunks

## Rebuilds dirty chunks now. Returns (mesh usec, collision usec, chunk count).
## defer_boxes: on dynamic bodies, queue box collision for the budget instead (the cut must be
## visible this frame; collision a frame or two later is not noticeable).
func _rebuild_dirty_chunks(defer_boxes := false) -> Vector3i:
	var mesh_time := 0
	var collision_time := 0
	# Re-pave first: chunks whose paving changed join the rebuild (see queue_collision).
	_collision.flush_paving()
	var count := _dirty.size()
	# A body's first build adds all its shapes at once: batch them (see begin_batch).
	var batch := _collision.begin_batch(count, _building_from_template or not _built_once)
	for ci: int in _mesh_dirty:
		if _dirty.has(ci):
			continue
		var t := Time.get_ticks_usec()
		var arrays := _mesh_chunk(ci)
		if freeze:
			# Trimesh collision is the mesh, so keep it in step (cheap, in place).
			_collision.rebuild_trimesh(ci, arrays)
		mesh_time += Time.get_ticks_usec() - t
	_mesh_dirty.clear()
	for ci: int in _dirty:
		# Rebuilt now, so no longer waiting in the budgeted queue.
		_deferred.erase(ci)
		if defer_boxes and not freeze:
			var t := Time.get_ticks_usec()
			_mesh_chunk(ci)
			mesh_time += Time.get_ticks_usec() - t
			_collision_queue[ci] = true
			request_work()
		else:
			var times := _rebuild_chunk(ci)
			mesh_time += times.x
			collision_time += times.y
			_collision_queue.erase(ci)
	_dirty.clear()
	_collision.end_batch(batch)
	var t := Time.get_ticks_usec()
	_flush_groups()
	mesh_time += Time.get_ticks_usec() - t
	return Vector3i(mesh_time, collision_time, count)


## Rebuilds queued work until this frame's VoxelBudget runs out: pending collision first (it
## affects how things move), then queued chunks.
func _rebuild_deferred() -> void:
	var t0 := Time.get_ticks_usec()
	var deadline := VoxelBudget.deadline()
	_collision.flush_paving()
	var batch := _collision.begin_batch(_deferred.size())
	for ci: int in _collision_queue.keys():
		if Time.get_ticks_usec() >= deadline:
			break
		_collision_queue.erase(ci)
		_collision.rebuild_collision(ci)
	for ci: int in _deferred.keys():
		if Time.get_ticks_usec() >= deadline:
			break
		_rebuild_chunk(ci)
		_deferred.erase(ci)
		_collision_queue.erase(ci)
	_collision.end_batch(batch)
	_flush_groups()
	VoxelBudget.report_used(Time.get_ticks_usec() - t0)


## The grid this body collides as, with its small holes filled (collision_pave), or null if it
## does not pave. Read only; for tests and debug views.
func get_paved_grid() -> VoxelGrid:
	return _collision.get_paved_grid()


## The collision settings a template's collision caches depend on, as one number.
func collision_key() -> int:
	return collision_cell * 2 + int(collision_pave)


## Queues chunk ci's collision (alone) for a rebuild, unless a rebuild of it is pending anyway.
## For paving that changed beyond the chunks an edit touched (see VoxelBodyCollision).
func queue_collision(ci: int) -> void:
	if not (_dirty.has(ci) or _mesh_dirty.has(ci) or _deferred.has(ci)):
		_collision_queue[ci] = true
		request_work()


## Mesh and collision for one chunk. Returns (mesh usec, collision usec).
func _rebuild_chunk(ci: int) -> Vector2i:
	var t0 := Time.get_ticks_usec()
	var arrays: Array
	if _building_from_template:
		if not template.chunk_arrays.has(ci):
			template.chunk_arrays[ci] = build_chunk_arrays(grid, ci) if _chunk_counts[ci] > 0 else []
		arrays = template.chunk_arrays[ci]
		_apply_chunk_mesh(ci, arrays)
	else:
		arrays = _mesh_chunk(ci)
	var t1 := Time.get_ticks_usec()
	if _building_from_template and _collision_cached and freeze:
		var faces: PackedVector3Array = template.chunk_faces.get(ci, PackedVector3Array())
		template.chunk_faces[ci] = _collision.rebuild_trimesh(ci, arrays, faces)
	elif _building_from_template and _collision_cached:
		var boxes: Array[Vector3i] = template.chunk_boxes.get(ci, [] as Array[Vector3i])
		template.chunk_boxes[ci] = _collision.rebuild_chunk(ci, arrays, boxes)
	else:
		_collision.rebuild_chunk(ci, arrays)
	return Vector2i(t1 - t0, Time.get_ticks_usec() - t1)


## Builds and applies chunk ci's mesh. Returns the mesh arrays ([] if the chunk is empty).
func _mesh_chunk(ci: int) -> Array:
	var arrays: Array = []
	if _chunk_counts[ci] > 0:
		var pt := VoxelProfile.begin()
		arrays = build_chunk_arrays(grid, ci)
		VoxelProfile.end(&"mesh.build", pt)
	var pa := VoxelProfile.begin()
	_apply_chunk_mesh(ci, arrays)
	VoxelProfile.end(&"mesh.apply", pa)
	return arrays


func _apply_chunk(ci: int, arrays: Array) -> void:
	_apply_chunk_mesh(ci, arrays)
	_collision.rebuild_chunk(ci, arrays)


func _apply_chunk_mesh(ci: int, arrays: Array) -> void:
	if _group_dims == Vector3i.ZERO:
		_set_instance_mesh(ci, arrays)
		return
	_chunk_arrays[ci] = arrays
	if _chunk_override.has(ci):
		_set_instance_mesh(ci, arrays)
	else:
		_group_dirty[_group_of(ci)] = true


## Grouped bodies: draws chunk ci on its own while it has an override, in its group otherwise.
func _show_chunk(ci: int) -> void:
	_set_instance_mesh(ci, _chunk_arrays[ci] if _chunk_override.has(ci) else [])


## Creates, updates or (for []) removes chunk ci's own mesh instance.
func _set_instance_mesh(ci: int, arrays: Array) -> void:
	var instance := _chunk_meshes[ci]
	if arrays.is_empty():
		if instance != null:
			instance.queue_free()
			_chunk_meshes[ci] = null
		return
	if instance == null:
		instance = _new_instance("Chunk%d" % ci)
		_chunk_meshes[ci] = instance
	instance.mesh = _shared_mesh("c%d" % ci, arrays)
	instance.material_override = _override_for(ci)


## Re-joins the render groups whose chunks changed.
func _flush_groups() -> void:
	if _group_dirty.is_empty():
		return
	for gi: int in _group_dirty:
		var parts: Array[Array] = []
		for ci in _group_chunks(gi):
			if not _chunk_override.has(ci):
				parts.append(_chunk_arrays[ci])
		var arrays := VoxelChunkMesher.join(parts)
		var instance := _group_meshes[gi]
		if arrays.is_empty():
			if instance != null:
				instance.queue_free()
				_group_meshes[gi] = null
			continue
		if instance == null:
			instance = _new_instance("Group%d" % gi)
			_group_meshes[gi] = instance
		instance.mesh = _shared_mesh("g%d" % gi, arrays)
		instance.material_override = _override_for(-1)
	_group_dirty.clear()


func _group_of(ci: int) -> int:
	var g := chunks.origin(ci) / VoxelChunkLayout.SIZE / _group_span
	return g.x + g.y * _group_dims.x + g.z * _group_dims.x * _group_dims.y


@warning_ignore("integer_division")
func _group_chunks(gi: int) -> PackedInt32Array:
	var g := Vector3i(gi % _group_dims.x, (gi / _group_dims.x) % _group_dims.y,
			gi / (_group_dims.x * _group_dims.y))
	var out := PackedInt32Array()
	for z in _group_span.z:
		for y in _group_span.y:
			for x in _group_span.x:
				var c := g * _group_span + Vector3i(x, y, z)
				if c.x < chunks.dims.x and c.y < chunks.dims.y and c.z < chunks.dims.z:
					out.append(chunks.index(c))
	return out


func _new_instance(instance_name: String) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = instance_name
	_lod.apply(instance)
	_visual.add_child(instance)
	return instance


## During a body's first build from a template, its meshes are the template's (made by the
## first copy); otherwise a new mesh.
func _shared_mesh(key: String, arrays: Array) -> Mesh:
	if not _building_from_template or color_offset != Vector3i.ZERO:
		return _make_mesh(arrays)
	if not template.meshes.has(key):
		template.meshes[key] = _make_mesh(arrays)
	return template.meshes[key]


func _make_mesh(arrays: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, VoxelChunkMesher.FORMAT)
	mesh.surface_set_material(0, _render_material)
	return mesh


## Mesh vertices are in voxel units; one scaled node holds every chunk mesh.
func _ensure_visual() -> void:
	if _visual != null:
		return
	if colors == null:
		colors = VoxelColors.build(grid, palette)
	_render_material = colors.material_for(color_offset)
	_lod.setup()
	_visual = Node3D.new()
	_visual.name = "Visual"
	_visual.scale = Vector3.ONE * voxel_size
	add_child(_visual)


## Heavy steel: grips, does not bounce. Shared by every body without its own material.
static func _default_physics_material() -> PhysicsMaterial:
	if _physics_material == null:
		_physics_material = PhysicsMaterial.new()
		_physics_material.friction = 0.8
		_physics_material.bounce = 0.0
	return _physics_material

#endregion


#region Fracture

func _pin_set() -> Dictionary[int, bool]:
	var pins: Dictionary[int, bool] = {}
	for idx in pinned_cells:
		pins[idx] = true
	return pins


func _has_split_work() -> bool:
	return not _pending_seeds.is_empty() or _splitter.is_running() or not _preparing.is_empty()


## Advances the split search and piece preparation within this frame's VoxelBudget.
func _process_split_work() -> void:
	var t0 := Time.get_ticks_usec()
	var deadline := VoxelBudget.deadline()
	var committed := false
	while Time.get_ticks_usec() < deadline:
		if not _preparing.is_empty():
			var piece := _preparing[0]
			var ps := VoxelProfile.begin()
			var ready_now := piece.step(self, deadline)
			VoxelProfile.end(&"split.piece_build", ps)
			if not ready_now:
				break
			ps = VoxelProfile.begin()
			_commit_piece(piece)
			VoxelProfile.end(&"split.commit", ps)
			_preparing.remove_at(0)
			committed = true
			if _preparing.is_empty():
				_removed_log.clear()
			continue
		if _splitter.is_running():
			var ss := VoxelProfile.begin()
			var done := _splitter.step(grid, deadline)
			VoxelProfile.end(&"split.search", ss)
			if not done:
				break
			for piece_cells in _splitter.take_result():
				_preparing.append(VoxelPieceBuild.new(piece_cells))
			continue
		if not _pending_seeds.is_empty():
			# Frozen bodies keep everything that still touches their pins or bottom layer.
			var sb := VoxelProfile.begin()
			_splitter.begin(grid, _pending_seeds, freeze, _pin_set())
			VoxelProfile.end(&"split.search", sb)
			_pending_seeds = PackedInt32Array()
			if not _splitter.is_running():
				# Finished at once: nothing to split off, or the native search found it all.
				for piece_cells in _splitter.take_result():
					_preparing.append(VoxelPieceBuild.new(piece_cells))
			continue
		break

	if committed:
		_rebuild_dirty_chunks()
		_after_shrink()
	var used := Time.get_ticks_usec() - t0
	VoxelBudget.report_used(used)
	VoxelStats.peak_background_usec = maxi(VoxelStats.peak_background_usec, used)


## Moves a prepared piece out of this body. Cheap: the expensive work happened in the piece.
## announce: emit piece_detached (not for split_off, which is set-up, not breakage).
func _commit_piece(piece: VoxelPieceBuild, announce := true) -> void:
	VoxelStats.pieces_detached += 1
	revision += 1
	var cells := grid.cells

	if piece.is_slag:
		var removed := PackedInt32Array()
		for idx in piece.cells:
			if cells[idx] != VoxelGrid.EMPTY:
				cells[idx] = VoxelGrid.EMPTY
				removed.append(idx)
		grid.cells = cells
		_apply_removed(removed)
		_announce_shape(removed)
		return

	# The piece leaves from inside this body's simple shape (a part from a hollow): collide
	# exactly around it; it goes simple again once the piece is clear (see simple_fits).
	var pd := VoxelProfile.begin()
	request_detailed_collision(PIECE_DETAIL_HOLD)
	VoxelProfile.end(&"commit.source_exact", pd)
	pd = VoxelProfile.begin()
	var body := piece.body
	var lo := piece.lo
	# Cells removed after they were copied: remove them from the piece too. The removal already
	# took them off this body's counts, so take them out of the piece's delta as well.
	for idx in _removed_log:
		var p := grid.position_of(idx)
		var local := p - lo
		if body.grid.is_inside(local) and body.grid.get_cell(local) != VoxelGrid.EMPTY:
			body.clear_cell(local)
			piece.uncount(idx, p, chunks.index_of_cell(p), grid, coarse, collision_cell)

	var paving := _collision.is_paving()
	for idx in piece.cells:
		cells[idx] = VoxelGrid.EMPTY
		if paving:
			_collision.note_changed(grid.position_of(idx))
	grid.cells = cells
	if coarse != null:
		# Counted per block while the piece was prepared, so this is one step per block.
		for k: int in piece.source_coarse_delta:
			_coarse_counts[k] -= piece.source_coarse_delta[k]
		_share_blocks(piece)
	_sum -= piece.sum_delta
	solid_count -= piece.count
	if tags != null:
		for slot in piece.material_delta.size():
			_material_counts[slot] -= piece.material_delta[slot]
		for slot in piece.part_delta.size():
			_part_counts[slot] -= piece.part_delta[slot]

	# Chunks along the cut were meshed ahead of time (against a grid copy without the piece).
	# Use them unless a later removal touched the chunk.
	var stale: Dictionary[int, bool] = {}
	for idx in _removed_log:
		chunks.add_chunks_around(grid.position_of(idx), stale)
	for ci: int in piece.source_chunk_delta:
		_chunk_counts[ci] -= piece.source_chunk_delta[ci]
		if stale.has(ci) or not piece.source_prebuilt.has(ci):
			_dirty[ci] = true
	VoxelProfile.end(&"commit.bookkeeping", pd)
	pd = VoxelProfile.begin()
	_collision.flush_paving()
	var batch := _collision.begin_batch(piece.source_chunk_delta.size())
	for ci: int in piece.source_chunk_delta:
		if not _dirty.has(ci):
			_apply_chunk(ci, piece.source_prebuilt[ci])
			_collision_queue.erase(ci)
	_collision.end_batch(batch)
	VoxelProfile.end(&"commit.source_chunks", pd)

	# Split checks still waiting for cells that now belong to the piece move with it.
	var keep := PackedInt32Array()
	for s in _pending_seeds:
		var local := grid.position_of(s) - lo
		if body.grid.is_inside(local) and body.grid.get_cell(local) != VoxelGrid.EMPTY:
			body._pending_seeds.append(body.grid.index_of(local))
		else:
			keep.append(s)
	_pending_seeds = keep
	shape_changed.emit(lo, lo + body.grid.size - Vector3i.ONE)

	if body.solid_count <= 0 or get_parent() == null:
		body.free()
		return
	pd = VoxelProfile.begin()
	heat.transfer_to(body, lo)
	VoxelProfile.end(&"commit.heat_transfer", pd)
	pd = VoxelProfile.begin()
	get_parent().add_child(body, true)
	VoxelProfile.end(&"commit.add_child", pd)
	body.global_transform = global_transform * Transform3D(Basis.IDENTITY, Vector3(lo) * voxel_size)
	if not freeze:
		# A piece moves with its source, but not with a crumb's whirl: a small body being melted
		# can spin up to Jolt's cap (47 rad/s) for a moment, and pieces cut off it were thrown
		# at up to 15 m/s.
		var spin := angular_velocity.limit_length(PIECE_MAX_SPIN)
		var lever := body.global_transform * body.center_of_mass - global_transform * center_of_mass
		body.linear_velocity = linear_velocity + spin.cross(lever)
		body.angular_velocity = spin
	if announce:
		piece_detached.emit(body)

#endregion
