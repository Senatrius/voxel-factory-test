class_name VoxelSpawnTemplate
extends RefCounted
## Everything a fresh copy of one preset variant starts from, worked out once and shared by
## every copy: the weathered grid, its materials and parts, colour textures, the voxel counts,
## and each chunk's mesh and collision boxes (filled by the first copy that builds them).
## Spawning the 200th crate is then mostly copying arrays.
##
## Nothing here is ever edited: bodies copy the grid, and their own edits never touch this.

## Which variant of its preset this is; -1 for a body made from a source of its own.
var variant := -1
var grid: VoxelGrid
var palette: PackedColorArray
## Each copy gets its own VoxelTags.copy() of this (same lists, own identity).
var tags: VoxelTags
var colors: VoxelColors

## Voxel counts, filled by the first copy.
var counted := false
var chunk_counts := PackedInt32Array()
var material_counts := PackedInt32Array()
var part_counts := PackedInt32Array()
var sum := Vector3i.ZERO
var solid_count := 0
var coarse_counts := PackedByteArray()
## Chunk index -> mesh arrays / collision boxes, filled as copies build them.
var chunk_arrays: Dictionary[int, Array] = {}
var chunk_boxes: Dictionary[int, Array] = {}
## Chunk index -> trimesh faces of frozen copies (with blocks or paving, not the drawn mesh).
var chunk_faces: Dictionary[int, PackedVector3Array] = {}
## The paved collision grid's cells (VoxelBody.collision_pave), shared by unedited copies.
var paved_cells := PackedByteArray()
## Which collision settings the collision caches above (boxes, faces, paving) were made with
## (VoxelBody.collision_key()); -1 until a copy builds. A copy with other settings (set on the
## body, not the preset) neither reads nor fills them.
var collision_key := -1
## Finished meshes ("c<chunk>" or "g<group>"), shared by every unedited copy: bodies never
## change a mesh in place, an edit gives the body a new one.
var meshes: Dictionary[String, Mesh] = {}

var _fingerprint := 0
var _fingerprinted := false
var _solid := -1


## A template for a grid and palette. source: for materials and parts (may be null).
func _init(p_grid: VoxelGrid, p_palette: PackedColorArray, source: VoxelSource) -> void:
	grid = p_grid
	palette = p_palette
	tags = VoxelTags.tag(grid, source) if source != null else null
	colors = VoxelColors.build(grid, palette)


## VoxelDelta.fingerprint() of the grid, worked out on first use.
func get_fingerprint() -> int:
	if not _fingerprinted:
		_fingerprint = VoxelDelta.fingerprint(grid)
		_fingerprinted = true
	return _fingerprint


## How many voxels an uncut copy has.
func get_solid_count() -> int:
	if _solid < 0:
		_solid = grid.cells.size() - grid.cells.count(VoxelGrid.EMPTY)
	return _solid


## A grid for a new copy: the template's cells, materials and parts, copied.
func copy_grid() -> VoxelGrid:
	var copy := VoxelGrid.new(grid.size)
	copy.cells = grid.cells.duplicate()
	copy.materials = grid.materials.duplicate()
	copy.parts = grid.parts.duplicate()
	return copy
