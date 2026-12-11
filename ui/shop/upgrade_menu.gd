class_name UpgradeMenu
extends CanvasLayer
## Upgrade shop, toggled with the menu action (Tab). Pauses the game while open. Has one
## UpgradeRow per upgrade in the catalog, so adding an UpgradeDef to data/upgrades.tres adds it
## here.

const ROW_SCENE := preload("res://ui/shop/upgrade_row.tscn")

var _rows: Array[UpgradeRow] = []

@onready var _money: Label = %Money
@onready var _row_list: VBoxContainer = %Rows


func _ready() -> void:
	visible = false
	for def in Upgrades.catalog.upgrades:
		var row: UpgradeRow = ROW_SCENE.instantiate()
		_row_list.add_child(row)
		row.setup(def)
		_rows.append(row)
	Wallet.changed.connect(func(_money_now: float) -> void: _refresh())
	Upgrades.changed.connect(func(_id: StringName) -> void: _refresh())


func is_open() -> bool:
	return visible


func open() -> void:
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh()


func close() -> void:
	visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(InputActions.MENU):
		if visible:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif visible and event.is_action_pressed(InputActions.CANCEL):
		close()
		get_viewport().set_input_as_handled()


func _refresh() -> void:
	if not visible:
		return
	_money.text = Wallet.format(Wallet.money)
	for row in _rows:
		row.refresh()
