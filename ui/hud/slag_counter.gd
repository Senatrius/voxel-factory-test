class_name SlagCounter
extends Label
## The slag total on the HUD while it changes: counts up through every unit (catching up within
## about half a second however much arrives at once, so a big melt reads as a stream of single
## pickups), then stays for GameSettings' HUD counter time and fades.

## How fast the shown number closes the gap (per second, exponential): 10 closes most of any
## gap in about half a second; the last few units go one a frame.
const CATCH_UP := 10.0
const FADE := 0.4

var _shown := 0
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
			# At least one unit a frame: every unit gets its tick.
			var gap := target - _shown
			_shown += maxi(1, ceili(gap * minf(1.0, CATCH_UP * delta)))
			_shown = mini(_shown, target)
		_hold = GameSettings.get_hud_counter_seconds()
		text = "Slag  %s" % Slag.format(_shown)
		modulate.a = 1.0
		return
	if modulate.a <= 0.0:
		return
	_hold -= delta
	if _hold <= 0.0:
		modulate.a = maxf(0.0, modulate.a - delta / FADE)


## The number shown now (it lags Slag.amount while counting up).
func get_shown() -> int:
	return _shown
