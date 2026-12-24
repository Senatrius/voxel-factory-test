extends Node
## Builds the ScrapHeaps of a level anew: drops target_count pieces from its table one after
## another, lets them settle, and saves how they lie to the heap's layout.
##   godot --headless --fixed-fps 60 --path . res://world/scrap_heap/settle_heaps.tscn [-- level=res://... heaps=HeapA,HeapB]
## With heaps=, only those are built; the others start as they were saved.

const DEFAULT_LEVEL := "res://levels/yard/yard.tscn"
## Steps between two pieces, and at least this many at the end.
const STEPS_BETWEEN := 30
const STEPS_AFTER := 300
## Longest it waits for the last pieces to come to rest.
const MAX_STEPS_AFTER := 6000


func _ready() -> void:
	var path := DEFAULT_LEVEL
	var only := PackedStringArray()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("level="):
			path = argument.trim_prefix("level=")
		elif argument.begins_with("heaps="):
			only = argument.trim_prefix("heaps=").split(",")
	seed(5)
	var level: Node = (load(path) as PackedScene).instantiate()
	var heaps: Array[ScrapHeap] = []
	for heap: ScrapHeap in level.find_children("*", "ScrapHeap", true, false):
		if only.is_empty() or heap.name in only:
			heaps.append(heap)
	for field in level.find_children("*", "JunkField", true, false):
		field.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(level)
	for heap in heaps:
		heap.set_physics_process(false)
	# What stands about must be where the level puts it, not where a rolling drum pushed it.
	await _steps(5)
	for heap: ScrapHeap in get_tree().get_nodes_in_group(ScrapHeap.GROUP):
		while heap not in heaps and not heap.is_stocked():
			await _steps(1)
	for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
		(node as VoxelBody).freeze = true
	for heap in heaps:
		await _settle(heap)
	get_tree().quit()


func _settle(heap: ScrapHeap) -> void:
	var bodies: Array[VoxelBody] = []
	while bodies.size() < heap.target_count:
		bodies.append(heap.drop(heap.table.pick()))
		await _steps(STEPS_BETWEEN)
	await _steps(STEPS_AFTER)
	var waited := STEPS_AFTER
	while waited < MAX_STEPS_AFTER and bodies.any(func(body: VoxelBody) -> bool: return not body.sleeping):
		await _steps(30)
		waited += 30
	bodies.sort_custom(func(a: VoxelBody, b: VoxelBody) -> bool: return a.global_position.y < b.global_position.y)
	var layout := heap.layout if heap.layout != null else ScrapHeapLayout.new()
	layout.presets.clear()
	layout.places.clear()
	var rolled := 0
	for body in bodies:
		var at := heap.to_local(body.global_transform * body.center_of_mass)
		if Vector2(at.x, at.z).length() > heap.reach - 1.0 or at.y < 0.0:
			rolled += 1
			continue
		layout.presets.append(body.preset)
		layout.places.append(heap.global_transform.affine_inverse() * body.global_transform)
	if layout.resource_path == "":
		push_error("%s has no layout saved as a file." % heap.name)
		return
	# Saving outside the editor drops the file's UID; scenes refer to it by that.
	var uid := ResourceLoader.get_resource_uid(layout.resource_path)
	ResourceSaver.save(layout)
	if uid != ResourceUID.INVALID_ID:
		ResourceSaver.set_uid(layout.resource_path, uid)
	print("%s: %d pieces, %d rolled away, %d still moving." % [heap.name, layout.presets.size(), rolled,
			bodies.filter(func(body: VoxelBody) -> bool: return not body.sleeping).size()])
	# Left in place for the next heap: a piece may have rolled over to it.
	for body in bodies:
		body.freeze = true


func _steps(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
