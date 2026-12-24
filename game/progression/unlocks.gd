extends Node
## Autoload "Unlocks": things the player owns for good once found or made (torch tips, scanner
## modes, tools). Ids are UnlockId constants. Saved with the game (SaveGame).

signal granted(id: StringName)
signal revoked(id: StringName)

var _owned: Dictionary[StringName, bool] = {}


## True for an empty id (needs nothing) or one the player has.
func has(id: StringName) -> bool:
	return id == &"" or _owned.has(id)


## Gives the player id. Returns false if they had it already.
func grant(id: StringName) -> bool:
	if id == &"" or _owned.has(id):
		return false
	_owned[id] = true
	granted.emit(id)
	return true


func revoke(id: StringName) -> void:
	if _owned.erase(id):
		revoked.emit(id)


func get_owned() -> Array[StringName]:
	return _owned.keys()


## Takes everything away (tests, a new game).
func reset() -> void:
	for id: StringName in _owned.keys():
		revoke(id)


func save_state() -> Dictionary:
	return {"owned": get_owned()}


## An empty state is a new game.
func load_state(state: Dictionary) -> void:
	reset()
	for id: StringName in state.get("owned", []):
		grant(id)
