class_name ErrorCounter
extends Logger
## Counts the engine and script errors logged while it is registered (OS.add_logger), so the
## test runner can fail a test that printed one: a script error aborts the function it happens
## in, which a test may not otherwise notice. Loggers can be called from any thread.

var _mutex := Mutex.new()
var _count := 0
var _first := ""


func _log_error(function: String, file: String, line: int, code: String, rationale: String,
		_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
	if error_type == ERROR_TYPE_WARNING:
		return
	_mutex.lock()
	_count += 1
	if _first.is_empty():
		_first = "%s (%s:%d in %s)" % [rationale if not rationale.is_empty() else code, file, line, function]
	_mutex.unlock()


func _log_message(_message: String, _error: bool) -> void:
	pass


## Errors since the last take, and the first of them; starts counting afresh.
func take() -> Array:
	_mutex.lock()
	var out := [_count, _first]
	_count = 0
	_first = ""
	_mutex.unlock()
	return out
