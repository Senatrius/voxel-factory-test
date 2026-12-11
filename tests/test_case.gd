class_name TestCase
extends Node
## Base class for the tests in tests/cases. Override run(); call check() for every assertion.
## Tests are nodes in a running game, so autoloads, physics and the real levels work.

const DEFAULT_LEVEL := "res://levels/yard/yard.tscn"

var failures := 0
var checks := 0
## The level loaded by load_level(), freed after the test.
var level: Node


## The test. May await (frames(), timers).
func run() -> void:
	pass


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("    ok    " if ok else "    FAIL  ") + what)


## Logs a value worth seeing in the output (timings, prices).
func note(text: String) -> void:
	print("    ..    " + text)


func frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


## Instances a level under this test and lets its spawners run.
func load_level(path := DEFAULT_LEVEL, junk := false) -> Node:
	level = load(path).instantiate()
	add_child(level)
	if not junk and level.has_node("JunkField"):
		level.get_node("JunkField").process_mode = Node.PROCESS_MODE_DISABLED
	await frames(5)
	return level


## Spawns a preset by path at a world position (bottom-centre pivot).
func spawn(preset_path: String, at: Vector3, yaw := 0.0) -> VoxelBody:
	var preset: VoxelBodyPreset = load(preset_path)
	return preset.spawn(level if level != null else self, Transform3D(Basis(Vector3.UP, yaw), at))


## Removes the given grid cells of a body, each with a small sphere.
func cut(body: VoxelBody, cells: Array, radius := 0.022) -> void:
	for c: Vector3i in cells:
		body.carve_sphere(body.to_global((Vector3(c) + Vector3.ONE * 0.5) * body.voxel_size), radius)


## Every VoxelBody in the tree.
func bodies() -> Array[VoxelBody]:
	var out: Array[VoxelBody] = []
	for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
		var body := node as VoxelBody
		if body != null and not body.is_queued_for_deletion():
			out.append(body)
	return out


## Bookkeeping check over every body; returns the number of inconsistent bodies.
func inconsistent_bodies() -> int:
	var bad := 0
	for body in bodies():
		var problem := body.validate()
		if problem != "":
			note("%s: %s" % [body.name, problem])
			bad += 1
	return bad
