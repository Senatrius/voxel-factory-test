@tool
class_name UpgradeCatalog
extends Resource
## The list of upgrades offered in the game, in menu order.

@export var upgrades: Array[UpgradeDef] = []
## Things found or made that multiply an upgrade's value.
@export var boosts: Array[UpgradeBoost] = []
