class_name CrucibleTerminal
extends PanelContainer
## Content of the crucible's screen: heat output, what is in the pool, how fast it melts, what
## melting has made so far (money and slag), and the crucible's own upgrades. Finds the nearest Crucible to its
## screen.

## How far the crucible may be from the screen (meters).
const CRUCIBLE_REACH := 4.0
## Seconds between updates of the readings.
const UPDATE_INTERVAL := 0.25

var crucible: Crucible
var _timer := 0.0

@onready var _heat: Label = %Heat
@onready var _load: Label = %Load
@onready var _rate: Label = %Rate
@onready var _melted: Label = %Melted
@onready var _earned: Label = %Earned
@onready var _slag: Label = %SlagMade
@onready var upgrades: UpgradePanel = %Upgrades


func _process(delta: float) -> void:
	if crucible == null:
		var screen := WorldScreen.of(self)
		if screen != null and screen.is_inside_tree():
			crucible = screen.find_nearest(Crucible.GROUP, CRUCIBLE_REACH) as Crucible
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = UPDATE_INTERVAL
	_refresh()


func _refresh() -> void:
	if crucible == null:
		for label in [_heat, _load, _rate, _melted, _earned, _slag]:
			label.text = "--"
		return
	var count := crucible.get_piece_count()
	_heat.text = "%d%%" % roundi(crucible.get_heat_multiplier() * 100.0)
	_load.text = "%d %s  ·  %.1f kg" % [count, "piece" if count == 1 else "pieces", crucible.get_load_kg()]
	_rate.text = "%.2f kg/s" % crucible.get_melt_rate()
	_melted.text = "%.1f kg" % crucible.total_melted_kg
	_earned.text = Wallet.format(crucible.total_earned)
	_slag.text = Slag.format(crucible.total_slag)
