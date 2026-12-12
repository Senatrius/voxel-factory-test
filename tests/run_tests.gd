extends Node
## Runs every test in tests/cases (files ending in _test.gd) one after another and quits with
## the number of failed checks as exit code. A test that logs an engine or script error fails
## one more check. Run headless:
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
	var errors := ErrorCounter.new()
	OS.add_logger(errors)
	for file in DirAccess.get_files_at(CASES_DIR):
		if not file.ends_with("_test.gd"):
			continue
		var test_name := file.trim_suffix("_test.gd")
		if not only.is_empty() and not only.has(test_name):
			continue
		print("%s" % test_name)
		var script := load(CASES_DIR + file) as GDScript
		if script == null or not script.can_instantiate():
			# A parse error: report it rather than hang on a test that can't run.
			print("    FAIL  %s doesn't load (parse error?)" % file)
			total_failures += 1
			total_checks += 1
			continue
		var test: TestCase = script.new()
		test.name = test_name
		add_child(test)
		errors.take()
		await test.run()
		var logged: Array = errors.take()
		test.check(logged[0] == 0, "no errors logged" if logged[0] == 0 else "%d error(s) logged, first: %s" % logged)
		total_failures += test.failures
		total_checks += test.checks
		test.queue_free()
		await get_tree().physics_frame
		# Leave nothing behind for the next test (pieces, loot, a paused tree).
		get_tree().paused = false
		for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
			node.queue_free()
		await get_tree().physics_frame
	OS.remove_logger(errors)
	print("%d checks, %d failed (%.1f s)" % [total_checks, total_failures, (Time.get_ticks_msec() - started) / 1000.0])
	get_tree().quit(total_failures)
