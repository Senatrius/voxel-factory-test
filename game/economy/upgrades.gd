extends Node
## Autoload "Upgrades": owned upgrade levels. Systems call get_value() and listen to changed.

signal changed(id: StringName)

const CATALOG_PATH := "res://data/upgrades.tres"

var catalog: UpgradeCatalog
var _levels: Dictionary[StringName, int] = {}
var _defs: Dictionary[StringName, UpgradeDef] = {}


func _ready() -> void:
	catalog = load(CATALOG_PATH) as UpgradeCatalog
	if catalog == null:
		push_error("Upgrades: could not load %s" % CATALOG_PATH)
		return
	for def in catalog.upgrades:
		_defs[def.id] = def


func get_level(id: StringName) -> int:
	return _levels.get(id, 0)


func get_def(id: StringName) -> UpgradeDef:
	return _defs.get(id)


## base modified by the upgrade's current level (base unchanged if the upgrade doesn't exist).
func get_value(id: StringName, base: float) -> float:
	var def: UpgradeDef = _defs.get(id)
	if def == null:
		return base
	return def.apply(base, get_level(id))


func is_maxed(id: StringName) -> bool:
	var def: UpgradeDef = _defs.get(id)
	return def == null or get_level(id) >= def.max_level


func get_cost(id: StringName) -> float:
	var def: UpgradeDef = _defs.get(id)
	return INF if def == null else def.cost_for_level(get_level(id))


func can_buy(id: StringName) -> bool:
	return not is_maxed(id) and Wallet.can_afford(get_cost(id))


func buy(id: StringName) -> bool:
	if is_maxed(id) or not Wallet.spend(get_cost(id)):
		return false
	_levels[id] = get_level(id) + 1
	changed.emit(id)
	return true


## The cheapest upgrade that isn't maxed, for "next goal" hints.
func cheapest() -> UpgradeDef:
	var best: UpgradeDef = null
	for def in catalog.upgrades:
		if is_maxed(def.id):
			continue
		if best == null or get_cost(def.id) < get_cost(best.id):
			best = def
	return best
