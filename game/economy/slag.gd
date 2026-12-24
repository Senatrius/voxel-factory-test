extends Node
## Autoload "Slag": slag collected from melting metal (torch beads reaching the player, the
## crucible). What everything is built and repaired with. A voxel gives a few hundredths
## (Appraisal), so the stock is a fraction; prices are whole units.

## units: slag added. world_position: where it came from, or Vector3.INF.
signal collected(units: float, world_position: Vector3)
signal spent(units: float)
signal changed(amount: float)

## Adding up thousands of small fractions drifts by less than this.
const TOLERANCE := 0.001
## Saves from when a voxel gave a whole unit have whole numbers: what those are worth now.
const OLD_UNIT := 0.02

var amount := 0.0
var total_collected := 0.0


func add(units: float, world_position := Vector3.INF) -> void:
	if units <= 0.0:
		return
	amount += units
	total_collected += units
	collected.emit(units, world_position)
	changed.emit(amount)


func can_afford(units: float) -> bool:
	return amount + TOLERANCE >= units


func spend(units: float) -> bool:
	if units < 0.0 or not can_afford(units):
		return false
	amount = maxf(amount - units, 0.0)
	spent.emit(units)
	changed.emit(amount)
	return true


## A price as text, thousands spaced: "12 480".
static func format(units: int) -> String:
	var digits := str(absi(units))
	var out := ""
	while digits.length() > 3:
		out = " " + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	return ("-" if units < 0 else "") + digits + out


## An amount as text: "3.14", "214.6", "1 280". Rounded down, so it never shows more than there is.
static func format_amount(units: float) -> String:
	units += TOLERANCE
	if units >= 1000.0:
		return format(floori(units))
	if units >= 100.0:
		return "%.1f" % (floorf(units * 10.0) / 10.0)
	return "%.2f" % (floorf(units * 100.0) / 100.0)


func save_state() -> Dictionary:
	return {"amount": amount, "total_collected": total_collected}


## An empty state is a new game.
func load_state(state: Dictionary) -> void:
	amount = _read(state, "amount")
	total_collected = _read(state, "total_collected")
	changed.emit(amount)


static func _read(state: Dictionary, key: String) -> float:
	var value: Variant = state.get(key, 0.0)
	return value * OLD_UNIT if value is int else float(value)
