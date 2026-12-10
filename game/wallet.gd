extends Node
## Autoload "Wallet": the player's money. Everything that pays goes through earn(), so the
## global price upgrade applies everywhere and feedback layers can show where money came from.

## amount: money actually added. world_position: where it came from, or Vector3.INF if nowhere
## in particular (e.g. collected slag beads, shown on the HUD instead).
signal earned(amount: float, world_position: Vector3)
signal spent(amount: float)
signal changed(money: float)

var money := 0.0
var total_earned := 0.0


func earn(base_amount: float, world_position := Vector3.INF) -> float:
	if base_amount <= 0.0:
		return 0.0
	var amount := base_amount * Upgrades.get_value(&"scrap_price", 1.0)
	money += amount
	total_earned += amount
	earned.emit(amount, world_position)
	changed.emit(money)
	return amount


func can_afford(cost: float) -> bool:
	return money + 0.0001 >= cost


func spend(cost: float) -> bool:
	if not can_afford(cost):
		return false
	money = maxf(money - cost, 0.0)
	spent.emit(cost)
	changed.emit(money)
	return true


static func format(amount: float) -> String:
	if amount >= 10000.0:
		return "$%s" % String.num(amount, 0)
	if amount >= 100.0:
		return "$%.1f" % amount
	return "$%.2f" % amount
