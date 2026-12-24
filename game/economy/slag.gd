extends Node
## Autoload "Slag": slag collected from melting, one unit per metal voxel melted (torch beads
## reaching the player, the crucible). The build material for blueprints and repairs later.
## Whole units, so the HUD counter can tick through every one (SlagCounter).

## units: slag added. world_position: where it came from, or Vector3.INF.
signal collected(units: int, world_position: Vector3)
signal spent(units: int)
signal changed(amount: int)

var amount := 0
var total_collected := 0


func add(units: int, world_position := Vector3.INF) -> void:
	if units <= 0:
		return
	amount += units
	total_collected += units
	collected.emit(units, world_position)
	changed.emit(amount)


func can_afford(units: int) -> bool:
	return amount >= units


func spend(units: int) -> bool:
	if units < 0 or not can_afford(units):
		return false
	amount -= units
	spent.emit(units)
	changed.emit(amount)
	return true


## Slag as text, thousands spaced: "12 480".
static func format(units: int) -> String:
	var digits := str(absi(units))
	var out := ""
	while digits.length() > 3:
		out = " " + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	return ("-" if units < 0 else "") + digits + out


func save_state() -> Dictionary:
	return {"amount": amount, "total_collected": total_collected}


## An empty state is a new game.
func load_state(state: Dictionary) -> void:
	amount = state.get("amount", 0)
	total_collected = state.get("total_collected", 0)
	changed.emit(amount)
