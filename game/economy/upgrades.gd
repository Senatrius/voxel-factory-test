extends Node
## Autoload "Upgrades": owned upgrade levels. Systems call get_value() and listen to changed.

signal changed(id: StringName)
## The player bought a level (not when one is loaded).
signal bought(id: StringName)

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
	Unlocks.granted.connect(_on_unlocks_changed)
	Unlocks.revoked.connect(_on_unlocks_changed)


func get_level(id: StringName) -> int:
	return _levels.get(id, 0)


func get_def(id: StringName) -> UpgradeDef:
	return _defs.get(id)


## base modified by the upgrade's current level and by what the player owns that boosts it (base
## unchanged if the upgrade doesn't exist).
func get_value(id: StringName, base: float) -> float:
	var def: UpgradeDef = _defs.get(id)
	if def == null:
		return base
	return def.apply(base, get_level(id)) * get_boost(id)


## What the things the player owns multiply this upgrade's value by (1.0: nothing).
func get_boost(id: StringName) -> float:
	var boost := 1.0
	for entry in catalog.boosts:
		if entry.upgrade == id and Unlocks.has(entry.unlock):
			boost *= entry.multiplier
	return boost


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
	bought.emit(id)
	return true


## Sets an upgrade's level directly (loading a save, tests). Clamped to 0..max_level.
func set_level(id: StringName, level: int) -> void:
	var def: UpgradeDef = _defs.get(id)
	if def == null:
		return
	_levels[id] = clampi(level, 0, def.max_level)
	changed.emit(id)


func _on_unlocks_changed(unlock: StringName) -> void:
	for entry in catalog.boosts:
		if entry.unlock == unlock:
			changed.emit(entry.upgrade)


func save_state() -> Dictionary:
	return {"levels": _levels.duplicate()}


## An empty state is a new game. Upgrades that no longer exist are dropped.
func load_state(state: Dictionary) -> void:
	var levels: Dictionary = state.get("levels", {})
	for id in _defs:
		set_level(id, int(levels.get(id, 0)))
