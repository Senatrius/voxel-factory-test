extends Node
## Autoload "Tickets": blueprint tickets. A ticket is found in the world and goes in the
## player's pocket (`carried`: it can't be dropped or lost); fed into the slot of the
## fabricator's console it is used up, and its blueprint is known from then on. Saved with the
## game (SaveGame).

signal picked_up(blueprint: Blueprint)
signal inserted(blueprint: Blueprint)

var _carried: Array[Blueprint] = []
var _known: Dictionary[StringName, bool] = {}


## Whether the fabricator can offer the blueprint.
func is_known(blueprint: Blueprint) -> bool:
	return blueprint != null and (blueprint.starts_known or _known.has(blueprint.id))


## The tickets in the player's pocket, oldest first.
func get_carried() -> Array[Blueprint]:
	return _carried


## A ticket goes into the pocket. False if it is there already or its blueprint is known.
func pick_up(blueprint: Blueprint) -> bool:
	if blueprint == null or is_known(blueprint) or _carried.has(blueprint):
		return false
	_carried.append(blueprint)
	picked_up.emit(blueprint)
	return true


## Feeds the oldest ticket in. Returns its blueprint, or null without a ticket.
func insert_next() -> Blueprint:
	if _carried.is_empty():
		return null
	var blueprint: Blueprint = _carried.front()
	learn(blueprint)
	return blueprint


## Makes a blueprint known (and uses up its ticket, if the player has it).
func learn(blueprint: Blueprint) -> void:
	_carried.erase(blueprint)
	if is_known(blueprint):
		return
	_known[blueprint.id] = true
	inserted.emit(blueprint)


func save_state() -> Dictionary:
	return {"known": _known.keys(), "carried": _carried.map(SaveContext.preset_key)}


## An empty state is a new game.
func load_state(state: Dictionary) -> void:
	_known.clear()
	_carried.clear()
	for id: StringName in state.get("known", []):
		_known[id] = true
	for key: String in state.get("carried", []):
		var blueprint := load(key) as Blueprint if ResourceLoader.exists(key) else null
		if blueprint != null:
			_carried.append(blueprint)
