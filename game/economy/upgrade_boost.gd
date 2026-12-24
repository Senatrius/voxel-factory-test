@tool
class_name UpgradeBoost
extends Resource
## Something the player owns for good that multiplies what an upgrade gives (a richer gas mix:
## torch power x2), on top of the levels bought. Listed in the UpgradeCatalog.

## Active once the player has this (UnlockId).
@export var unlock: StringName
## The upgrade whose value it multiplies (UpgradeId).
@export var upgrade: StringName
@export var multiplier := 2.0
## For the player: "Torch power x2".
@export var label := ""
