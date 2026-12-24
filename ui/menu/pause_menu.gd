class_name PauseMenu
extends CanvasLayer
## Esc: pauses the game and offers to save, start over or quit. Quitting saves first.

## Seconds the "are you sure" on New game waits for the second press.
const CONFIRM_SECONDS := 4.0

var _confirm_left := 0.0

@onready var _resume: Button = %Resume
@onready var _save: Button = %Save
@onready var _new_game: Button = %NewGame
@onready var _quit: Button = %Quit
@onready var _status: Label = %Status


func _ready() -> void:
	visible = false
	_resume.pressed.connect(close)
	_save.pressed.connect(_on_save)
	_new_game.pressed.connect(_on_new_game)
	_quit.pressed.connect(_on_quit)
	SaveGame.saved.connect(func(_automatic: bool) -> void: _update())
	SaveGame.problem.connect(func(text: String) -> void: _status.text = text)


# Unhandled, so anything above it can take Esc first.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(InputActions.CANCEL):
		return
	get_viewport().set_input_as_handled()
	if visible:
		close()
	else:
		open()


func open() -> void:
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_confirm_left = 0.0
	_update()
	_resume.grab_focus()


func close() -> void:
	visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if _confirm_left > 0.0:
		_confirm_left -= delta
		if _confirm_left <= 0.0:
			_update()


func _update() -> void:
	var saving := SaveGame.is_open()
	_save.visible = saving
	_new_game.visible = saving
	_new_game.text = "Erase progress? Press again" if _confirm_left > 0.0 else "New game"
	_quit.text = "Save and quit" if saving else "Quit"
	_status.text = _describe_last_save() if saving else "This game is not being saved."


func _describe_last_save() -> String:
	var at := SaveGame.get_saved_at()
	if at == 0:
		return "Not saved yet."
	@warning_ignore("integer_division")
	var minutes := (int(Time.get_unix_time_from_system()) - at) / 60
	if minutes < 1:
		return "Saved just now."
	if minutes < 60:
		return "Last saved %d min ago." % minutes
	return "Last saved %s." % Time.get_datetime_string_from_unix_time(at + Time.get_time_zone_from_system().bias * 60, true)


func _on_save() -> void:
	SaveGame.save()


func _on_new_game() -> void:
	if _confirm_left <= 0.0:
		_confirm_left = CONFIRM_SECONDS
		_update()
		return
	SaveGame.start_new_game()


func _on_quit() -> void:
	if SaveGame.is_open() and not SaveGame.save_now():
		# Don't throw progress away silently: say so, and quit on the second press.
		_quit.pressed.disconnect(_on_quit)
		_quit.pressed.connect(get_tree().quit)
		_quit.text = "Quit without saving"
		return
	get_tree().quit()
