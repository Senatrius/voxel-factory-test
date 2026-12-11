extends Node
## Runs every test in tests/cases (files ending in _test.gd) one after another and quits with
## the number of failed checks as exit code. Run headless:
##   godot --headless --path . res://tests/run_tests.tscn
## Pass test names after "--" to run only those: ... res://tests/run_tests.tscn -- economy

const CASES_DIR := "res://tests/cases/"


func _ready() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	var only := OS.get_cmdline_user_args()
	var total_failures := 0
	var total_checks := 0
	var started := Time.get_ticks_msec()
	for file in DirAccess.get_files_at(CASES_DIR):
		if not file.ends_with("_test.gd"):
			continue
		var test_name := file.trim_suffix("_test.gd")
		if not only.is_empty() and not only.has(test_name):
			continue
		print("%s" % test_name)
		var test: TestCase = load(CASES_DIR + file).new()
		test.name = test_name
		add_child(test)
		await test.run()
		total_failures += test.failures
		total_checks += test.checks
		test.queue_free()
		await get_tree().physics_frame
		# Leave nothing behind for the next test (pieces, loot, a paused tree).
		get_tree().paused = false
		for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
			node.queue_free()
		await get_tree().physics_frame
	print("%d checks, %d failed (%.1f s)" % [total_checks, total_failures, (Time.get_ticks_msec() - started) / 1000.0])
	get_tree().quit(total_failures)
