class_name SlagCounter
extends Label
## The slag total on the HUD while it changes: runs up to it (catching up within about half a
## second however much arrives at once, so a big melt reads as a stream of small pickups), then stays for GameSettings' HUD counter time and fades.

## How fast the shown number closes the gap (per second, exponential): 14 closes most of any
## gap in about half a second; the last bit goes MIN_STEP a frame.
const CATCH_UP := 14.0
const MIN_STEP := 0.05
const FADE := 0.4

var _shown := 0.0
var _hold := 0.0


func _ready() -> void:
	_shown = Slag.amount
	modulate.a = 0.0
	text = ""


func _process(delta: float) -> void:
	var target := Slag.amount
	if target != _shown:
		if target < _shown:
			_shown = target
		else:
			var gap := target - _shown
			_shown += maxf(MIN_STEP, gap * minf(1.0, CATCH_UP * delta))
			_shown = minf(_shown, target)
		_hold = GameSettings.get_hud_counter_seconds()
		text = "Slag  %s" % Slag.format_amount(_shown)
		modulate.a = 1.0
		return
	if modulate.a <= 0.0:
		return
	_hold -= delta
	if _hold <= 0.0:
		modulate.a = maxf(0.0, modulate.a - delta / FADE)


## The number shown now (it lags Slag.amount while counting up).
func get_shown() -> float:
	return _shown
