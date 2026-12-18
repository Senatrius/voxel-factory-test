extends Node
## Autoload "GameSettings": player settings, kept in user://settings.cfg. A settings screen
## will edit these (none yet); read them here and listen to `changed`.

signal changed(key: StringName)

const PATH := "user://settings.cfg"
const SECTION := "game"

## Seconds HUD counters (slag) stay up after they stop changing, before they fade. Longer for
## players who need more time to read; 0 hides them as soon as they settle.
const HUD_COUNTER_SECONDS := &"hud_counter_seconds"

const DEFAULTS := {
	HUD_COUNTER_SECONDS: 2.5,
}
const LIMITS := {
	HUD_COUNTER_SECONDS: Vector2(0.0, 30.0),
}

var _values := {}


func _ready() -> void:
	_values = DEFAULTS.duplicate()
	var file := ConfigFile.new()
	if file.load(PATH) == OK:
		for key: StringName in DEFAULTS:
			_values[key] = _clamped(key, file.get_value(SECTION, key, DEFAULTS[key]))


func get_value(key: StringName) -> Variant:
	return _values.get(key, DEFAULTS.get(key))


## Sets a setting (clamped to its limits) and, unless save is false, writes the file.
func set_value(key: StringName, value: Variant, save := true) -> void:
	if not DEFAULTS.has(key):
		push_error("Unknown setting %s" % key)
		return
	_values[key] = _clamped(key, value)
	if save:
		var file := ConfigFile.new()
		file.load(PATH)
		file.set_value(SECTION, key, _values[key])
		file.save(PATH)
	changed.emit(key)


func get_hud_counter_seconds() -> float:
	return get_value(HUD_COUNTER_SECONDS)


func _clamped(key: StringName, value: Variant) -> Variant:
	if LIMITS.has(key) and (value is float or value is int):
		var limits: Vector2 = LIMITS[key]
		return clampf(float(value), limits.x, limits.y)
	return value
