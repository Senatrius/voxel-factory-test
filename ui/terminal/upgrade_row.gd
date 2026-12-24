class_name UpgradeRow
extends HBoxContainer
## One upgrade on a terminal: name with level pips, description, and a buy button.

var _id: StringName

@onready var _name: Label = %Name
@onready var _description: Label = %Description
@onready var _buy: Button = %Buy


## Call after the row is in the tree.
func setup(def: UpgradeDef) -> void:
	_id = def.id
	_description.text = def.description
	_buy.pressed.connect(Upgrades.buy.bind(_id))
	refresh()


func get_upgrade_id() -> StringName:
	return _id


func get_buy_button() -> Button:
	return _buy


func refresh() -> void:
	var def := Upgrades.get_def(_id)
	_name.text = "%s   %s" % [def.display_name, _pips(Upgrades.get_level(_id), def.max_level)]
	var boost := Upgrades.get_boost(_id)
	if boost > 1.0:
		_name.text += "  x%s" % String.num(boost, 2)
	if Upgrades.is_maxed(_id):
		_buy.text = "Maxed"
		_buy.disabled = true
	else:
		_buy.text = "%s  %s" % [def.describe_step(), Wallet.format(Upgrades.get_cost(_id))]
		_buy.disabled = not Upgrades.can_buy(_id)


static func _pips(level: int, max_level: int) -> String:
	return "■".repeat(level) + "□".repeat(max_level - level)
