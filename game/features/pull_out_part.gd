class_name PullOutPart
extends SlidingPanel
## Runs one item of a PullOutFeature: E slides the item straight out of its socket (`slide`),
## then lets it go: on along the same line (the model keeps it clear), tossed a little up and
## towards whoever pulled it, so it arcs out of the prop and lands near them. Gone for good
## once the item is out, or once any of its voxels is cut or carried off with another piece
## (then it is salvage like any other part).

## The item's voxels (grid indices in the prop).
var cells := PackedInt32Array()
## Speed it is let go at, on out of the socket (m/s, on top of the prop's velocity).
var pull_speed := 1.8
## Added towards whoever pulled it (level) and as much upwards (m/s).
var toss_speed := 0.8

var _cell_set: Dictionary[int, bool] = {}


func _ready() -> void:
	for idx in cells:
		_cell_set[idx] = true
	super()
	body.voxels_removed.connect(_on_voxels_removed)


## True while the item is still in its socket and can be pulled.
func is_available() -> bool:
	return not is_done()


func _handle_bounds() -> AABB:
	var lo := Vector3i.MAX
	var hi := Vector3i.MIN
	for idx in cells:
		var p := body.grid.position_of(idx)
		lo = lo.min(p)
		hi = hi.max(p)
	return AABB(Vector3(lo) * body.voxel_size, Vector3(hi - lo + Vector3i.ONE) * body.voxel_size)


## Small: only offered when the crosshair is on (or right next to) this item.
func _handle_reach(bounds: AABB) -> float:
	return bounds.size.length() * 0.5 + body.voxel_size


## All of the item, or nothing if any of it is gone (a piece may have taken voxels away
## without a removal).
func _cells() -> PackedInt32Array:
	var solid := body.grid.cells
	for idx in cells:
		if solid[idx] == VoxelGrid.EMPTY:
			return PackedInt32Array()
	return cells


func _release_velocity(piece: VoxelBody) -> Vector3:
	var out := (body.global_basis * slide).normalized() * pull_speed
	var toward := Vector3.ZERO
	if _by != null:
		toward = (_by.global_position - piece.global_transform * piece.center_of_mass) * Vector3(1.0, 0.0, 1.0)
		toward = toward.normalized() if toward.length_squared() > 0.0001 else Vector3.ZERO
	return out + (toward + Vector3.UP) * toss_speed


func _on_voxels_removed(removed: PackedInt32Array) -> void:
	if is_done():
		return
	for idx in removed:
		if _cell_set.has(idx):
			_interactable.enabled = false
			return
