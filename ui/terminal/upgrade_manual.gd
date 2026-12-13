class_name UpgradeManual
extends VBoxContainer
## The workshop terminal's upgrades as a service manual: a tab per tool or machine, its
## schematic (UpgradeSchematic: click a part to select it), and for the selected part what the
## next level changes in the game's own terms (UpgradeDef.describe_value), its cost and Install.

## Tabs: label, schematic key (UpgradeSchematic.parts_for).
const TABS := [["Torch", "torch"], ["Grab", "grab"], ["Crucible", "crucible"], ["Trade", "trade"]]

var _tab_buttons: Array[Button] = []
var _tab := ""

@onready var _tabs: HBoxContainer = %Tabs
@onready var _schematic: UpgradeSchematic = %Schematic
@onready var _name: Label = %Name
@onready var _description: Label = %Description
@onready var _stat: Label = %Stat
@onready var _value: Label = %Value
@onready var _cost: Label = %Cost
@onready var _install: Button = %Install


func _ready() -> void:
	var group := ButtonGroup.new()
	for tab: Array in TABS:
		var button := Button.new()
		button.text = tab[0]
		button.toggle_mode = true
		button.button_group = group
		button.theme_type_variation = &"TerminalButton"
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(show_tab.bind(tab[1]))
		_tabs.add_child(button)
		_tab_buttons.append(button)
	_schematic.part_selected.connect(func(_id: StringName) -> void: _refresh())
	_install.pressed.connect(func() -> void: Upgrades.buy(_schematic.selected))
	Wallet.changed.connect(func(_money: float) -> void: _refresh())
	Upgrades.changed.connect(func(_id: StringName) -> void: _refresh())
	show_tab(TABS[0][1])


## Shows a tab's schematic and selects its first part.
func show_tab(key: String) -> void:
	_tab = key
	for i in TABS.size():
		_tab_buttons[i].set_pressed_no_signal(TABS[i][1] == key)
	_schematic.set_parts(UpgradeSchematic.parts_for(key))
	var hotspots := _schematic.get_hotspots()
	_schematic.select(hotspots[0] if not hotspots.is_empty() else &"")


## Selects an upgrade, on whichever tab shows it.
func select(upgrade_id: StringName) -> void:
	for tab: Array in TABS:
		for part in UpgradeSchematic.parts_for(tab[1]):
			if part.upgrade_id == upgrade_id:
				if _tab != tab[1]:
					show_tab(tab[1])
				_schematic.select(upgrade_id)
				return


func get_selected_id() -> StringName:
	return _schematic.selected


func get_schematic() -> UpgradeSchematic:
	return _schematic


func get_install_button() -> Button:
	return _install


func get_tab_buttons() -> Array[Button]:
	return _tab_buttons


func _refresh() -> void:
	var def := Upgrades.get_def(_schematic.selected)
	_install.visible = def != null
	if def == null:
		_name.text = ""
		_description.text = ""
		_stat.text = ""
		_value.text = ""
		_cost.text = ""
		return
	var level := Upgrades.get_level(def.id)
	_name.text = "%s   %d / %d" % [def.display_name, level, def.max_level]
	_description.text = def.description
	_stat.text = def.stat_label
	if Upgrades.is_maxed(def.id):
		_value.text = def.describe_value(level)
		_cost.text = "Fully upgraded"
		_install.text = "Maxed"
		_install.disabled = true
	else:
		_value.text = "%s  →  %s" % [def.describe_value(level), def.describe_value(level + 1)]
		_cost.text = "Cost  %s" % Wallet.format(Upgrades.get_cost(def.id))
		_install.text = "Install"
		_install.disabled = not Upgrades.can_buy(def.id)
