class_name PartsBinTerminal
extends PanelContainer
## Content of the parts bin's screen: what is in the bin, what each thing pays, a Sell button
## per item and one to sell everything. Finds the nearest PartsBin to its screen.

## How far the bin may be from the screen (meters).
const BIN_REACH := 4.0

var bin: PartsBin
## The items the rows were made for. Rows are only rebuilt when this changes, so a button isn't
## replaced under the cursor in the middle of a click.
var _shown: Array[VoxelBody] = []

@onready var _rows: VBoxContainer = %Rows
@onready var _empty: Label = %Empty
@onready var _total: Label = %Total
@onready var _sell_all: Button = %SellAll


func _ready() -> void:
	_sell_all.pressed.connect(func() -> void: if bin != null: bin.sell_all())
	# Prices change with the Scrap buyer upgrade.
	Upgrades.changed.connect(func(_id: StringName) -> void: _refresh())
	_refresh()


func _process(_delta: float) -> void:
	if bin == null:
		_find_bin()


func _find_bin() -> void:
	var screen := WorldScreen.of(self)
	if screen == null or not screen.is_inside_tree():
		return
	bin = screen.find_nearest(PartsBin.GROUP, BIN_REACH) as PartsBin
	if bin != null:
		bin.contents_changed.connect(_refresh)
		_refresh()
		set_process(false)


## The Sell button for an item in the bin (for tests), or null.
func get_sell_button(body: VoxelBody) -> Button:
	for row in _rows.get_children():
		if row.get_meta(&"item", null) == body:
			return row.get_node("Sell") as Button
	return null


func get_sell_all_button() -> Button:
	return _sell_all


func _refresh() -> void:
	if not is_node_ready():
		return
	var items: Array[VoxelBody] = []
	if bin != null:
		items = bin.get_items()
	if items != _shown:
		for row in _rows.get_children():
			_rows.remove_child(row)
			row.queue_free()
		for body in items:
			_rows.add_child(_make_row(body))
		_shown = items
	else:
		for row in _rows.get_children():
			var body := row.get_meta(&"item") as VoxelBody
			if is_instance_valid(body):
				_show_price(row, body)
	_empty.visible = items.is_empty()
	var total := bin.get_total() if bin != null else 0.0
	_total.text = "%d %s   ·   %s" % [items.size(), "item" if items.size() == 1 else "items", Wallet.format(total)]
	_sell_all.disabled = total <= 0.0


func _make_row(body: VoxelBody) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.set_meta(&"item", body)
	row.add_theme_constant_override(&"separation", 12)
	var label := Label.new()
	label.theme_type_variation = &"TerminalText"
	label.text = Appraisal.label(body)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	row.add_child(label)
	var price := Label.new()
	price.name = "Price"
	price.theme_type_variation = &"TerminalText"
	row.add_child(price)
	var sell := Button.new()
	sell.name = "Sell"
	sell.theme_type_variation = &"TerminalButton"
	sell.text = "Sell"
	sell.focus_mode = Control.FOCUS_NONE
	sell.custom_minimum_size = Vector2(90, 36)
	sell.pressed.connect(func() -> void: if bin != null: bin.sell(body))
	row.add_child(sell)
	_show_price(row, body)
	return row


func _show_price(row: Control, body: VoxelBody) -> void:
	var amount := PartsBin.price_of(body)
	(row.get_node("Price") as Label).text = Wallet.format(amount) if amount > 0.0 else "scrap: melt it"
	(row.get_node("Sell") as Button).disabled = amount <= 0.0
