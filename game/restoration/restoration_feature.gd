@tool
class_name RestorationFeature
extends PropFeature
## The prop starts out as a wreck: its sections are missing, and the player rebuilds them in
## place with slag, in order (see Restoration). What is in no section is there from the start.
## Put it before the features that use the finished machine.

@export var sections: Array[RestorationSection] = []

## Which cells each section holds, per look of the model (the same for each, but cheap to keep).
var _cells: Dictionary[VoxelSpawnTemplate, Array] = {}


func apply(body: VoxelBody) -> void:
	var missing := PackedInt32Array()
	for section_cells: PackedInt32Array in _get_cells(body.original):
		missing.append_array(section_cells)
	body.lift_cells(missing)
	_add(body, 0)


func save_state(body: VoxelBody, _context: SaveContext) -> Variant:
	for node in find_nodes(body):
		return (node as Restoration).save_state()
	return null


## The body is back already with exactly the voxels it had.
func load_state(body: VoxelBody, state: Dictionary, _context: SaveContext) -> void:
	_add(body, state.get("section", 0)).running = state.get("running", false)


func _add(body: VoxelBody, current: int) -> Restoration:
	var restoration := Restoration.new()
	restoration.name = "Restoration"
	restoration.sections = sections
	restoration.current = clampi(current, 0, sections.size())
	if restoration.current < sections.size():
		restoration.cells = _get_cells(body.original)
	attach(body, restoration)
	return restoration


func _get_cells(original: VoxelSpawnTemplate) -> Array:
	if not _cells.has(original):
		_cells[original] = _sort_cells(original.grid)
	return _cells[original]


## The cells of each section in the order they are built: bottom layer first, each layer row by
## row, every other row backwards.
func _sort_cells(grid: VoxelGrid) -> Array:
	var out: Array[PackedInt32Array] = []
	var claimed := PackedByteArray()
	claimed.resize(grid.cells.size())
	for section in sections:
		var mine := PackedInt32Array()
		for box in section.boxes:
			var lo := Vector3i(box.position.round()).clamp(Vector3i.ZERO, grid.size)
			var hi := Vector3i(box.end.round()).clamp(Vector3i.ZERO, grid.size)
			_sort_box(grid, lo, hi, section.ragged, claimed, mine)
		out.append(mine)
	return out


static func _sort_box(grid: VoxelGrid, lo: Vector3i, hi: Vector3i, ragged: int, claimed: PackedByteArray,
		mine: PackedInt32Array) -> void:
	var width := hi.x - lo.x
	if width <= 0:
		return
	var cells := grid.cells
	# Stumps: per column, whether everything from the box's bottom up to here still stands.
	var standing := PackedByteArray()
	standing.resize(width * maxi(0, hi.z - lo.z))
	standing.fill(1)
	for y in range(lo.y, hi.y):
		for z in range(lo.z, hi.z):
			var row := y * grid.stride_y + z * grid.stride_z
			if cells.slice(row + lo.x, row + hi.x).count(VoxelGrid.EMPTY) == width:
				if y < lo.y + ragged:
					for i in width:
						standing[(z - lo.z) * width + i] = 0
				continue
			var backwards := (y + z) % 2 == 1
			for i in width:
				var x := hi.x - 1 - i if backwards else lo.x + i
				var idx := row + x
				var solid := cells[idx] != VoxelGrid.EMPTY
				if y < lo.y + ragged:
					var column := (z - lo.z) * width + x - lo.x
					if standing[column] == 1:
						if solid and claimed[idx] == 0 and y < lo.y + _stump_height(x, z, ragged) \
								and (y > lo.y or y == 0 or cells[idx - grid.stride_y] != VoxelGrid.EMPTY):
							continue
						standing[column] = 0
				if solid and claimed[idx] == 0:
					claimed[idx] = 1
					mine.append(idx)


## 0..ragged, in patches: slopes a few voxels wide with a jagged edge.
@warning_ignore("integer_division")
static func _stump_height(x: int, z: int, ragged: int) -> int:
	var slope := 0.5 + 0.5 * sin(x * 0.23 + 1.7 * sin(z * 0.11)) * cos(z * 0.19)
	var jag := float(hash(Vector2i(x / 2, z / 2)) % 100) / 100.0
	return roundi((slope * 0.7 + jag * 0.3) * ragged)
