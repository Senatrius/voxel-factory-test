class_name GameHud
extends CanvasLayer
## Player-facing HUD: money (rolling counter that pulses on income), recent gains, what the
## crosshair is on and what it is worth, tool hints, and the next upgrade to aim for.

@export var torch: TorchTool
@export var grab: GrabTool

var _money: Label
var _gain: Label
var _target: Label
var _hint: Label
var _goal: Label
var _shown_money := 0.0
var _recent := 0.0
var _recent_timer := 0.0
var _pulse: Tween


func _ready() -> void:
	_build()
	Wallet.earned.connect(_on_earned)
	Wallet.spent.connect(func(_cost: float) -> void: _shown_money = Wallet.money)


func _build() -> void:
	var money_box := VBoxContainer.new()
	money_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	money_box.offset_left = -360.0
	money_box.offset_right = -24.0
	money_box.offset_top = 16.0
	money_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	add_child(money_box)
	_money = _label(56, HORIZONTAL_ALIGNMENT_RIGHT, Color(1.0, 0.9, 0.5))
	money_box.add_child(_money)
	_gain = _label(30, HORIZONTAL_ALIGNMENT_RIGHT, Color(0.6, 1.0, 0.5))
	money_box.add_child(_gain)

	var crosshair := _label(28, HORIZONTAL_ALIGNMENT_CENTER, Color.WHITE)
	crosshair.text = "+"
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	crosshair.offset_left = -20.0
	crosshair.offset_right = 20.0
	crosshair.offset_top = -20.0
	crosshair.offset_bottom = 20.0
	crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(crosshair)

	_target = _label(24, HORIZONTAL_ALIGNMENT_CENTER, Color(1.0, 1.0, 1.0))
	_centered(_target, 40.0)
	_hint = _label(22, HORIZONTAL_ALIGNMENT_CENTER, Color(1.0, 0.75, 0.5))
	_centered(_hint, 74.0)

	_goal = _label(24, HORIZONTAL_ALIGNMENT_LEFT, Color(0.85, 0.85, 0.85))
	_goal.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_goal.offset_left = 24.0
	_goal.offset_right = 900.0
	_goal.offset_top = -92.0
	_goal.offset_bottom = -60.0
	add_child(_goal)

	var controls := _label(18, HORIZONTAL_ALIGNMENT_LEFT, Color(1.0, 1.0, 1.0, 0.55))
	controls.text = "WASD move   LMB torch / throw   E grab   Tab upgrades   F3 debug   Esc quit"
	controls.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	controls.offset_left = 24.0
	controls.offset_right = 1000.0
	controls.offset_top = -48.0
	controls.offset_bottom = -20.0
	add_child(controls)


func _label(font_size: int, align: HorizontalAlignment, color: Color) -> Label:
	var label := Label.new()
	label.horizontal_alignment = align
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_color", color)
	label.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	label.add_theme_constant_override(&"outline_size", maxi(font_size / 6, 4))
	return label


## Places a label horizontally centered, `below` pixels under the screen center.
func _centered(label: Label, below: float) -> void:
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	label.offset_left = -500.0
	label.offset_right = 500.0
	label.offset_top = below
	label.offset_bottom = below + 32.0
	add_child(label)


func _on_earned(amount: float, _world_position: Vector3) -> void:
	_recent += amount
	_recent_timer = 1.6
	if _pulse != null:
		_pulse.kill()
	_money.pivot_offset = _money.size * Vector2(1.0, 0.5)
	_money.scale = Vector2.ONE * 1.12
	_pulse = create_tween()
	_pulse.tween_property(_money, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	# Rolling counter: catches up quickly, so income visibly ticks up.
	_shown_money = lerpf(_shown_money, Wallet.money, 1.0 - exp(-10.0 * delta))
	if absf(_shown_money - Wallet.money) < 0.005:
		_shown_money = Wallet.money
	_money.text = Wallet.format(_shown_money)

	_recent_timer -= delta
	if _recent_timer > 0.0:
		_gain.text = "+" + Wallet.format(_recent)
		_gain.modulate.a = clampf(_recent_timer / 0.5, 0.0, 1.0)
	else:
		_recent = 0.0
		_gain.text = ""

	_target.text = _describe_target()
	var hint := grab.hint if grab != null and grab.hint != "" else (torch.hint if torch != null else "")
	_hint.text = hint
	_goal.text = _describe_goal()


func _describe_target() -> String:
	if grab == null:
		return ""
	if grab.is_holding():
		return "Holding %s  ·  %.1f kg  ·  %s   [LMB throw, E drop]" % [
			grab.held.display_name, grab.held.mass, Wallet.format(_worth(grab.held))]
	var body := grab.looked_at
	if body == null:
		return ""
	if body.freeze:
		return "%s  ·  %s of scrap  ·  fixed in place" % [body.display_name, Wallet.format(_worth(body))]
	var lift := "[E grab]" if grab.can_carry(body) else "too heavy - cut it"
	return "%s  ·  %.1f kg  ·  %s   %s%s" % [
		body.display_name, body.mass, Wallet.format(_worth(body)), lift, _describe_parts(body)]


func _worth(body: VoxelBody) -> float:
	return body.get_value() * Upgrades.get_value(&"scrap_price", 1.0)


## Second line listing the parts inside, with their condition and bin price.
func _describe_parts(body: VoxelBody) -> String:
	var lines := PackedStringArray()
	if not body.is_salvaged():
		for entry in body.get_parts():
			if entry[1] >= (entry[0] as VoxelPart).min_integrity:
				lines.append((entry[0] as VoxelPart).display_name)
		return "" if lines.is_empty() else "\ninside: " + ", ".join(lines) + "  - cut them free"
	for entry in body.get_parts():
		var part: VoxelPart = entry[0]
		var integrity: float = entry[1]
		var price := part.value_at(integrity) * Upgrades.get_value(&"scrap_price", 1.0)
		if price > 0.0:
			lines.append("%s %d%% %s" % [part.display_name, roundi(integrity * 100.0), Wallet.format(price)])
		else:
			lines.append("%s %d%% wrecked" % [part.display_name, roundi(integrity * 100.0)])
	if lines.is_empty():
		return ""
	return "\n" + "  ·  ".join(lines)


func _describe_goal() -> String:
	var next := Upgrades.cheapest()
	if next == null:
		return "All upgrades bought"
	var cost := Upgrades.get_cost(next.id)
	if Wallet.can_afford(cost):
		var flash := 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.008)
		_goal.modulate = Color(1.0, 0.85, 0.3) * flash
		return "Upgrade ready: %s  %s   [Tab]" % [next.display_name, Wallet.format(cost)]
	_goal.modulate = Color.WHITE
	return "Next: %s  %s / %s   [Tab]" % [next.display_name, Wallet.format(Wallet.money), Wallet.format(cost)]
