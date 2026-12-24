class_name VolumeSlider
extends HBoxContainer
## One volume setting (GameSettings) as a named slider. Heard as it moves; saved when let go.

@export var title := "Volume"
@export var setting := &"master_volume"

@onready var _title: Label = $Title
@onready var _slider: HSlider = $Slider
@onready var _value: Label = $Value


func _ready() -> void:
	_title.text = title
	_slider.value_changed.connect(_on_moved)
	_slider.drag_ended.connect(func(_moved: bool) -> void: _set_setting(true))
	GameSettings.changed.connect(func(key: StringName) -> void:
		if key == setting:
			_show())
	_show()


func _show() -> void:
	var volume: float = GameSettings.get_value(setting)
	_slider.set_value_no_signal(volume * 100.0)
	_value.text = "%d%%" % roundi(volume * 100.0)


func _on_moved(_new_value: float) -> void:
	# Dragging changes it many times a second: the file is written at the end. The keys and the
	# wheel have no end to wait for.
	_set_setting(not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))


func _set_setting(save: bool) -> void:
	GameSettings.set_value(setting, _slider.value / 100.0, save)
