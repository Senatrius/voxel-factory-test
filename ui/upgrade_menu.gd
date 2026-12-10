class_name UpgradeMenu
extends CanvasLayer
## Upgrade shop, toggled with "menu" (Tab). Pauses the game while open. Rows are built from
## the Upgrades catalog, so adding an UpgradeDef to res://game/upgrades.tres adds it here.

var _panel: Control
var _rows: Dictionary[StringName, Dictionary] = {}
var _money: Label


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	visible = false
	Wallet.changed.connect(func(_m: float) -> void: _refresh())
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
	if event.is_action_pressed("menu"):
		if visible:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _build() -> void:
	# Full-screen blocker: clicks outside the panel must not reach the game.
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.55)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(760.0, 0.0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	shade.add_child(panel)
	_panel = panel

	var margin := MarginContainer.new()
	for side in [&"margin_left", &"margin_right", &"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 20)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 10)
	margin.add_child(column)

	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "Workshop"
	title.add_theme_font_size_override(&"font_size", 32)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_money = Label.new()
	_money.add_theme_font_size_override(&"font_size", 32)
	_money.add_theme_color_override(&"font_color", Color(1.0, 0.9, 0.5))
	header.add_child(_money)
	column.add_child(HSeparator.new())

	for def in Upgrades.catalog.upgrades:
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 16)
		column.add_child(row)
		var text := VBoxContainer.new()
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(text)
		var name_label := Label.new()
		name_label.add_theme_font_size_override(&"font_size", 22)
		text.add_child(name_label)
		var description := Label.new()
		description.text = def.description
		description.add_theme_color_override(&"font_color", Color(0.75, 0.75, 0.75))
		text.add_child(description)
		var button := Button.new()
		button.custom_minimum_size = Vector2(170.0, 48.0)
		button.add_theme_font_size_override(&"font_size", 20)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(Upgrades.buy.bind(def.id))
		row.add_child(button)
		_rows[def.id] = {"name": name_label, "button": button}

	var footer := Label.new()
	footer.text = "Tab or Esc to close"
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_theme_color_override(&"font_color", Color(1.0, 1.0, 1.0, 0.5))
	column.add_child(footer)


func _refresh() -> void:
	if not visible:
		return
	_money.text = Wallet.format(Wallet.money)
	for id: StringName in _rows:
		var def := Upgrades.get_def(id)
		var level := Upgrades.get_level(id)
		var row := _rows[id]
		(row.name as Label).text = "%s   %s" % [def.display_name, _pips(level, def.max_level)]
		var button := row.button as Button
		if Upgrades.is_maxed(id):
			button.text = "Maxed"
			button.disabled = true
		else:
			button.text = "%s  %s" % [def.describe_step(), Wallet.format(Upgrades.get_cost(id))]
			button.disabled = not Upgrades.can_buy(id)


static func _pips(level: int, max_level: int) -> String:
	return "■".repeat(level) + "□".repeat(max_level - level)
