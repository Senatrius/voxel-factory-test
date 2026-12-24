extends Node
## Autoload "SaveGame": keeps the game on disk. One save, in user://saves/: the player's
## progress (money, slag, upgrades, unlocks) and every level they have been in, as it was left
## (WorldSave).
##
## Gameplay opens the level that is being played; it is put back as saved before its first
## frame, and saved every few minutes (GameSettings.AUTOSAVE_MINUTES), from the pause menu and
## on the way out. A level that is not the running scene (a test's) is left alone.
##
## A save is collected on the main thread in one go, so everything in it fits together, then
## worked out, compressed and written on a worker thread.

## A save was written. `automatic`: by the timer, nobody asked for it.
signal saved(automatic: bool)
## Something the player should know: a save failed, or could not be read.
signal problem(text: String)

const PATH := "user://saves/save.dat"
## Command line argument (after "--") to play a new game that is never saved, leaving the save
## alone: for working on a level (Project Settings > Editor > Run > Main Run Args: "-- no-save").
const NO_SAVE_ARGUMENT := "no-save"

var file := SaveFile.new(PATH)

## The level being kept, or null.
var _level: Node
## Other levels' state, by scene path, as read.
var _worlds := {}
var _timer := 0.0
var _saved_at := 0
var _task := -1
var _writing: WorldSave
var _write_error := OK
var _automatic := false
## Set when the save on disk must not be overwritten (it is from a newer version).
var _locked := false
## Told to whoever listens once the HUD is there.
var _pending_problem := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _notification(what: int) -> void:
	# The window's close button: the tree quits right after this.
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_now()


## Starts keeping `level`: loads the player's progress now, and the level's state once it is
## ready. Call while the level enters the tree.
func open(level: Node) -> void:
	_finish_task()
	_level = level
	_timer = 0.0
	_locked = NO_SAVE_ARGUMENT in OS.get_cmdline_user_args()
	var data := {}
	match SaveFile.Result.MISSING if _locked else file.read(data):
		SaveFile.Result.DAMAGED:
			_pending_problem = "The save file is damaged. Starting a new game; the old file was kept."
			file.set_aside()
		SaveFile.Result.TOO_NEW:
			_pending_problem = "The save is from a newer version of the game. Nothing will be saved."
			_locked = true
	if not _pending_problem.is_empty():
		push_warning(_pending_problem)
	load_progress(data.get("progress", {}))
	_worlds = data.get("worlds", {})
	_saved_at = data.get("saved_at", 0)
	level.ready.connect(_restore_level, CONNECT_ONE_SHOT)
	level.tree_exiting.connect(_close.bind(level), CONNECT_ONE_SHOT)


## Whether a level is being kept (saving is possible).
func is_open() -> bool:
	return is_instance_valid(_level) and _level.is_inside_tree() and not _locked


## Unix time of the last save, 0 if there is none.
func get_saved_at() -> int:
	return _saved_at


## Saves without holding up the game: a short collection now, the rest in the background.
## False if there is nothing to save or one is still being written.
func save(automatic := false) -> bool:
	if not is_open() or _task >= 0:
		return false
	_automatic = automatic
	_timer = 0.0
	var data := _collect()
	_task = WorkerThreadPool.add_task(_write.bind(data), false, "Write save")
	return true


## Saves and waits until it is on disk (quitting). Returns whether it is.
func save_now() -> bool:
	_finish_task()
	if not save():
		return false
	_finish_task()
	return _write_error == OK


func save_and_quit() -> void:
	save_now()
	get_tree().quit()


## Puts the save aside and starts the level over.
func start_new_game() -> void:
	_finish_task()
	file.set_aside()
	_level = null
	get_tree().paused = false
	get_tree().reload_current_scene()


func save_progress() -> Dictionary:
	return {
		"wallet": Wallet.save_state(), "slag": Slag.save_state(),
		"upgrades": Upgrades.save_state(), "unlocks": Unlocks.save_state(),
		"tickets": Tickets.save_state(),
	}


## Empty: a new game.
func load_progress(progress: Dictionary) -> void:
	Unlocks.load_state(progress.get("unlocks", {}))
	Tickets.load_state(progress.get("tickets", {}))
	Upgrades.load_state(progress.get("upgrades", {}))
	Wallet.load_state(progress.get("wallet", {}))
	Slag.load_state(progress.get("slag", {}))


## A problem met while loading, before there was a HUD to show it; "" if none. Clears it.
func take_problem() -> String:
	var text := _pending_problem
	_pending_problem = ""
	return text


func _physics_process(delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		_finish_task()
	if not is_open() or get_tree().paused:
		return
	var minutes := GameSettings.get_autosave_minutes()
	_timer += delta
	if minutes > 0.0 and _timer >= minutes * 60.0:
		save(true)


func _restore_level() -> void:
	WorldSave.note_spawners(_level)
	var world: Dictionary = _worlds.get(_level.scene_file_path, {})
	if not world.is_empty():
		WorldSave.restore(_level, world)


func _close(level: Node) -> void:
	if _level == level:
		_level = null


func _collect() -> Dictionary:
	_writing = WorldSave.capture(_level)
	# A copy: the worker reads it while the game goes on.
	_worlds = _worlds.duplicate()
	_worlds[_level.scene_file_path] = _writing.data
	_saved_at = int(Time.get_unix_time_from_system())
	return {"saved_at": _saved_at, "progress": save_progress(), "worlds": _worlds}


## On the worker thread.
func _write(data: Dictionary) -> void:
	_writing.finish()
	_write_error = file.write(data)


## Waits for the write if it is still going, and tells how it went.
func _finish_task() -> void:
	if _task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_writing.remember()
	_writing = null
	if _write_error == OK:
		saved.emit(_automatic)
	else:
		push_warning("Saving failed: %s" % error_string(_write_error))
		problem.emit("Saving failed: %s" % error_string(_write_error))
