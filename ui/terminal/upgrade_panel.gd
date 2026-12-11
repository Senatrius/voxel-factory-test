class_name UpgradePanel
extends ScrollContainer
## A scrolling list of upgrades with buy buttons, one UpgradeRow each. Shows every upgrade in the
## catalog (data/upgrades.tres), or only `upgrade_ids` when set, so one machine's screen can
## offer just its own upgrades while the workshop terminal offers them all.

const ROW_SCENE := preload("res://ui/terminal/upgrade_row.tscn")

## Upgrades to list, in this order. Empty: all of them, in catalog order.
@export var upgrade_ids: Array[StringName] = []

var _rows: Array[UpgradeRow] = []

@onready var _row_list: VBoxContainer = %Rows


func _ready() -> void:
	for def in _listed():
		var row: UpgradeRow = ROW_SCENE.instantiate()
		_row_list.add_child(row)
		row.setup(def)
		_rows.append(row)
	Wallet.changed.connect(func(_money: float) -> void: _refresh())
	Upgrades.changed.connect(func(_id: StringName) -> void: _refresh())


func get_rows() -> Array[UpgradeRow]:
	return _rows


func _listed() -> Array[UpgradeDef]:
	var defs: Array[UpgradeDef] = []
	if upgrade_ids.is_empty():
		defs.assign(Upgrades.catalog.upgrades)
		return defs
	for id in upgrade_ids:
		var def := Upgrades.get_def(id)
		if def == null:
			push_warning("UpgradePanel: no upgrade '%s' in the catalog." % id)
		else:
			defs.append(def)
	return defs


func _refresh() -> void:
	for row in _rows:
		row.refresh()
