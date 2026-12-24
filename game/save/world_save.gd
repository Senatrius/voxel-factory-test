class_name WorldSave
extends RefCounted
## Turns a running level into plain data and back.
##
## Every VoxelBody becomes a short record: its preset and look (variant), where it is, and only
## if it was cut, which voxels are missing (VoxelDelta); a piece also says which box of the
## original it covers. What a prop carries (door, contents, device) is saved by its
## PropFeatures. Things the level itself places (VoxelSpawner) are known by the spawner's path:
## a spawner the save knows but has no body for made something that is gone, and one it doesn't
## know is new in the level since then and spawns as usual.
##
## Not saved: heat, blasts, puddles, and crumbs: cut-off bits under CRUMB_VOXELS voxels with no
## salvage part in them.
##
## capture() runs on the main thread and only collects; working out what is missing from cut
## bodies is most of the cost and is left to finish(), which may run on a worker thread.

const CRUMB_VOXELS := 32
## Slower than this (m/s, rad/s) counts as lying still.
const STILL := 0.02
## Things that fell out of the world to below this height (m) are not saved.
const LOST_HEIGHT := -100.0

## The level as data. Cut bodies lack their "cut" until finish() ran.
var data := {}

var _jobs: Array[Job] = []

## What was worked out for bodies at the last save, by instance id: most cut bodies are not
## touched again.
static var _cache: Dictionary[int, Job] = {}


## Collects the level's state.
static func capture(level: Node) -> WorldSave:
	var out := WorldSave.new()
	out._capture(level)
	return out


## Works out the missing voxels of cut bodies. Thread-safe: touches nothing but this object.
func finish() -> void:
	for job in _jobs:
		if not job.done:
			job.runs = VoxelDelta.encode(job.cells, job.size, job.offset, job.original.cells, job.original.size)
			job.done = true
			job.cells = PackedByteArray()
		if not job.runs.is_empty():
			job.record["cut"] = job.runs


## Main thread, after finish(): keeps the results for the next save.
func remember() -> void:
	_cache.clear()
	for job in _jobs:
		job.record = {}
		_cache[job.body_id] = job


func _capture(level: Node) -> void:
	var context := SaveContext.new()
	var runs := {}
	var wires := {}
	for wire in _wires(level):
		var path := level.get_path_to(wire)
		wires[path] = {}
		var bodies := wire.get_bodies()
		for i in bodies.size():
			if is_instance_valid(bodies[i]):
				runs[bodies[i].get_instance_id()] = [path, i]
	# The original grids of cables, for the pieces cut from them.
	var run_of_original := {}
	for wire in _wires(level):
		var originals := wire.get_run_originals()
		for i in originals.size():
			run_of_original[originals[i]] = [level.get_path_to(wire), i]

	var found: Array[VoxelBody] = []
	for node in level.get_tree().get_nodes_in_group(VoxelBody.GROUP):
		var body := node as VoxelBody
		if body != null and level.is_ancestor_of(body) and not body.is_queued_for_deletion() \
				and body.solid_count > 0 and body.global_position.y > LOST_HEIGHT and not _is_crumb(body):
			found.append(body)

	# What props carry first: containers decide which of their things are records.
	var features: Dictionary[VoxelBody, Dictionary] = {}
	for body in found:
		var saved := _save_features(body, context)
		if not saved.is_empty():
			features[body] = saved

	var records := []
	for body in found:
		if context.is_left_out(body):
			continue
		var id := body.get_instance_id()
		if runs.has(id):
			var run: Array = runs[id]
			var entry := {}
			wires[run[0]][run[1]] = entry
			_add_cut(body, entry)
			continue
		var record := _save_body(body, level, run_of_original, context)
		if record.is_empty():
			continue
		if features.has(body):
			record.features = features[body]
		records.append(record)

	var nodes := {}
	for node in level.get_tree().get_nodes_in_group(SaveContext.GROUP):
		if level.is_ancestor_of(node) and not node.is_queued_for_deletion():
			nodes[level.get_path_to(node)] = node.call(&"save_state", context)

	var deployed := []
	for node in level.get_tree().get_nodes_in_group(Fabricator.DEPLOYED_GROUP):
		if level.is_ancestor_of(node) and not node.is_queued_for_deletion():
			var blueprint: Resource = node.get_meta(Fabricator.BLUEPRINT_META)
			deployed.append([SaveContext.preset_key(blueprint), SaveContext.pack_transform((node as Node3D).global_transform)])

	data = {
		"spawners": level.get_meta(&"spawners", []),
		"bodies": records,
		"wires": wires,
		"nodes": nodes,
		"deployed": deployed,
	}


func _save_body(body: VoxelBody, level: Node, run_of_original: Dictionary, context: SaveContext) -> Dictionary:
	var record := {"id": context.id_of(body), "name": String(body.name)}
	if body.original == null:
		push_warning("Save: %s was built by hand and is not saved" % body.name)
		return {}
	if body.original.variant >= 0:
		record.preset = SaveContext.preset_key(body.preset)
		if record.preset.is_empty():
			push_warning("Save: the preset of %s has no file; not saved" % body.name)
			return {}
		record.variant = body.original.variant
	elif run_of_original.has(body.original):
		record.run = run_of_original[body.original]
	else:
		push_warning("Save: what %s was made from is unknown; not saved" % body.name)
		return {}
	var parent := level.get_path_to(body.get_parent())
	if parent != ^".":
		record.parent = parent
	if not body.spawner_path.is_empty():
		record.spawner = body.spawner_path
	if body.anchored:
		record.anchored = true
	# A fixed prop is where its spawner stands: if the level moves it later, it moves along.
	if not body.anchored or body.spawner_path.is_empty():
		record.at = SaveContext.pack_transform(body.global_transform)
	if body.linear_velocity.length() > STILL or body.angular_velocity.length() > STILL:
		record.velocity = [body.linear_velocity, body.angular_velocity]
	elif body.sleeping:
		record.sleeping = true
	if not body.is_lit():
		record.dark = true
	# Its simple shape may not fit where it lies (in a nook, with something inside it): made
	# simple there it would push its neighbours away, hard.
	if not body.anchored and body.is_collision_detailed():
		record.exact = true
	if _is_piece(body):
		record.box = [body.color_offset, body.grid.size]
		if body.tags != null:
			# Pieces of one object know each other by their tags (a door fits only its cabinet).
			record.object = body.tags.get_instance_id()
	elif body.tags != null and body.solid_count != body.original.get_solid_count():
		record.object = body.tags.get_instance_id()
	var blocks := body.get_suppressed_blocks()
	if not blocks.is_empty():
		record.blocks = PackedInt32Array(blocks.keys())
	if body.is_fracturing():
		record.fracturing = true
	_add_cut(body, record)
	return record


## Queues working out what is missing from the body, if anything is.
func _add_cut(body: VoxelBody, record: Dictionary) -> void:
	var original := body.original
	if not _is_piece(body) and body.solid_count == original.get_solid_count():
		return
	record.shape = original.get_fingerprint()
	var id := body.get_instance_id()
	var job: Job = _cache.get(id)
	if job == null or job.revision != body.revision or job.original != original.grid:
		job = Job.new()
		job.body_id = id
		job.revision = body.revision
		job.cells = body.grid.cells
		job.size = body.grid.size
		job.offset = body.color_offset
		job.original = original.grid
	job.record = record
	_jobs.append(job)


static func _save_features(body: VoxelBody, context: SaveContext) -> Dictionary:
	var out := {}
	var preset := body.preset as ScrapPreset
	if preset == null:
		return out
	for i in preset.features.size():
		var feature := preset.features[i]
		var state: Variant = feature.save_state(body, context) if feature != null else null
		if state != null:
			out[i] = state
	return out


static func _is_piece(body: VoxelBody) -> bool:
	return body.original != null and (body.color_offset != Vector3i.ZERO or body.grid.size != body.original.grid.size)


static func _is_crumb(body: VoxelBody) -> bool:
	if body.solid_count >= CRUMB_VOXELS or not _is_piece(body):
		return false
	if body.tags != null:
		for slot in range(1, body.tags.parts.size()):
			if body.get_part_count(slot) > 0:
				return false
	return true


static func _wires(level: Node) -> Array[Wire]:
	var out: Array[Wire] = []
	for wire in PowerGrid.get_wires():
		if level.is_ancestor_of(wire):
			out.append(wire)
	return out


## The spawners a freshly loaded level has. Call once every node is ready, before they spawn,
## for new games too: a save says which spawners it knew.
static func note_spawners(level: Node) -> void:
	var paths := []
	for spawner in _spawners(level):
		paths.append(spawner.get_level_path())
	level.set_meta(&"spawners", paths)


static func _spawners(level: Node) -> Array[VoxelSpawner]:
	var out: Array[VoxelSpawner] = []
	for node in level.find_children("*", "VoxelSpawner", true, false):
		out.append(node as VoxelSpawner)
	return out


## Puts a level back as `saved` (WorldSave.data) describes. The level must be freshly loaded:
## in the tree and ready, its spawners still waiting (they spawn deferred).
static func restore(level: Node, saved: Dictionary) -> void:
	var context := SaveContext.new()
	var known := {}
	for path: NodePath in saved.get("spawners", []):
		known[path] = true
	# Where the level's own things go, and out with every spawner the save has an answer for.
	var spots: Dictionary[NodePath, VoxelSpawner] = {}
	for spawner in _spawners(level):
		var path := spawner.get_level_path()
		if known.has(path):
			spots[path] = spawner

	var wires: Dictionary[NodePath, Wire] = {}
	for wire in _wires(level):
		wires[level.get_path_to(wire)] = wire

	var tags_of := {}
	var restored: Array[Array] = []
	for record: Dictionary in saved.get("bodies", []):
		var spot: VoxelSpawner = spots.get(record.get("spawner", ^""))
		if record.get("anchored", false) and not record.has("at") and spot == null:
			# Fixed, and the level no longer has a place for it.
			continue
		var body := _make_body(record, wires, tags_of)
		if body == null:
			if spot != null:
				# Its model changed: let the level make a new one.
				spots.erase(record.spawner)
			continue
		body.spawner_path = record.get("spawner", ^"")
		body.anchored = record.get("anchored", false)
		body.set_suppressed_blocks(record.get("blocks", PackedInt32Array()))
		var at := SaveContext.unpack_transform(record.at) if record.has("at") else spot.get_body_transform(body.get_extent())
		if spot != null and spot.is_inside_tree():
			# Out of the way first, so the body gets its name.
			spot.cancel()
		if record.get("exact", false):
			# Until its simple shape fits again, as for any piece.
			body.request_detailed_collision(VoxelBody.PIECE_DETAIL_HOLD)
		body.name = record.get("name", body.name)
		var parent := level.get_node_or_null(record.get("parent", ^".") as NodePath)
		VoxelBodyPreset.add_at(body, parent if parent != null else level, at)
		if record.has("velocity"):
			body.linear_velocity = record.velocity[0]
			body.angular_velocity = record.velocity[1]
		if record.get("dark", false):
			body.set_lit(false)
		if record.get("fracturing", false):
			body.search_for_splits()
		if record.has("run"):
			body.collision_layer = PhysicsLayers.WORLD
			body.collision_mask = PhysicsLayers.WORLD
		context.add_body(record.id, body)
		restored.append([body, record])
	for path in spots:
		if spots[path].is_inside_tree():
			spots[path].cancel()

	_restore_wires(level, saved.get("wires", {}))
	for entry in restored:
		_load_features(entry[0], entry[1].get("features", {}), context)
	context.finish()

	var nodes: Dictionary = saved.get("nodes", {})
	for path: NodePath in nodes:
		var node := level.get_node_or_null(path)
		if node != null and node.is_in_group(SaveContext.GROUP):
			node.call(&"load_state", nodes[path], context)
	for entry: Array in saved.get("deployed", []):
		var blueprint := load(entry[0]) as Blueprint if ResourceLoader.exists(entry[0]) else null
		if blueprint != null and blueprint.deploys != null:
			Fabricator.deploy(blueprint, level, SaveContext.unpack_transform(entry[1]))
	# Last: anything done to a body wakes it.
	var asleep: Array[VoxelBody] = []
	for entry in restored:
		if entry[1].get("sleeping", false) and not (entry[0] as VoxelBody).freeze:
			asleep.append(entry[0])
	put_to_sleep(level.get_tree(), asleep)


## Puts bodies made just now to sleep where they are. The physics engine only takes a new body
## in on its next step, awake: held still until then, or a heap of them would start to slide.
static func put_to_sleep(tree: SceneTree, bodies: Array[VoxelBody]) -> void:
	for body in bodies:
		body.freeze = true
	await tree.physics_frame
	await tree.physics_frame
	for body in bodies:
		if is_instance_valid(body):
			body.freeze = false
			body.sleeping = true


static func _make_body(record: Dictionary, wires: Dictionary[NodePath, Wire], tags_of: Dictionary) -> VoxelBody:
	var preset: VoxelBodyPreset
	var original: VoxelSpawnTemplate
	if record.has("run"):
		var wire: Wire = wires.get(record.run[0])
		if wire == null or record.run[1] >= wire.get_run_originals().size():
			return null
		original = wire.get_run_originals()[record.run[1]]
		preset = wire.preset
	else:
		preset = SaveContext.load_preset(record.preset)
		if preset == null:
			return null
		original = preset.get_template(int(record.variant) % preset.get_variant_count())
	if not record.has("box") and not record.has("cut"):
		return preset.create_body(null, original.variant)
	if record.get("shape", 0) != original.get_fingerprint():
		# Its model was changed since: what was cut from it can't be told any more. Pieces go,
		# the thing itself is whole again.
		if record.has("box") or record.has("spawner"):
			return null
		return preset.create_body(null, original.variant)
	var offset: Vector3i = record.box[0] if record.has("box") else Vector3i.ZERO
	var size: Vector3i = record.box[1] if record.has("box") else original.grid.size
	var grid := VoxelDelta.decode(record.get("cut", PackedInt32Array()), size, offset, original.grid)
	if grid == null:
		return null
	var object: int = record.get("object", 0)
	var body := preset.create_partial_body(original, grid, offset, tags_of.get(object))
	if object != 0:
		tags_of[object] = body.tags
	return body


## Cables build themselves whole when the level loads: cut them where they were cut.
static func _restore_wires(level: Node, saved: Dictionary) -> void:
	for wire in _wires(level):
		var path := level.get_path_to(wire)
		if not saved.has(path):
			continue
		var runs: Dictionary = saved[path]
		var bodies := wire.get_bodies()
		for i in bodies.size():
			var body := bodies[i]
			if not runs.has(i):
				body.remove_cells(VoxelDelta.missing_cells(PackedInt32Array([0, body.grid.cells.size()]), body.grid))
			elif runs[i].has("cut") and runs[i].get("shape", 0) == body.original.get_fingerprint():
				body.remove_cells(VoxelDelta.missing_cells(runs[i].cut, body.grid))


static func _load_features(body: VoxelBody, states: Dictionary, context: SaveContext) -> void:
	var preset := body.preset as ScrapPreset
	if preset == null:
		return
	for i: int in states:
		if i < preset.features.size() and preset.features[i] != null:
			preset.features[i].load_state(body, states[i], context)


## One cut body: what to compare, and the result.
class Job:
	var body_id := 0
	var revision := 0
	var cells: PackedByteArray
	var size: Vector3i
	var offset: Vector3i
	var original: VoxelGrid
	var runs: PackedInt32Array
	var done := false
	## Where the result goes ("cut").
	var record := {}
