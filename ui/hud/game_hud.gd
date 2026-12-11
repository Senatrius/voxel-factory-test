class_name GameHud
extends CanvasLayer
## Player-facing HUD: money (rolling counter that pulses on income), recent gains, what the
## crosshair is on and what it is worth, tool hints, and the next upgrade to aim for.
## Layout and styles live in game_hud.tscn and the game theme; this script fills in the text.

## Seconds the "+$" line stays after the last income, and how long it fades.
const GAIN_HOLD := 1.6
const GAIN_FADE := 0.5
## How quickly the money counter catches up (1/s).
const COUNTER_SPEED := 10.0
const READY_COLOR := Color(1.0, 0.85, 0.3)

var _player: Player
var _shown_money := 0.0
var _recent := 0.0
var _recent_timer := 0.0
var _pulse: Tween

@onready var _money: Label = %Money
@onready var _gain: Label = %Gain
@onready var _target: Label = %Target
@onready var _hint: Label = %Hint
@onready var _goal: Label = %Goal


func _ready() -> void:
	Wallet.earned.connect(_on_earned)
	Wallet.spent.connect(func(_cost: float) -> void: _shown_money = Wallet.money)


func _process(delta: float) -> void:
	if _player == null:
		_player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	_update_money(delta)
	_target.text = _describe_target()
	_hint.text = _current_hint()
	_goal.text = _describe_goal()


func _on_earned(amount: float, _world_position: Vector3) -> void:
	_recent += amount
	_recent_timer = GAIN_HOLD
	if _pulse != null:
		_pulse.kill()
	_money.pivot_offset = _money.size * Vector2(1.0, 0.5)
	_money.scale = Vector2.ONE * 1.12
	_pulse = create_tween()
	_pulse.tween_property(_money, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _update_money(delta: float) -> void:
	# Rolling counter: catches up quickly, so income visibly ticks up.
	_shown_money = lerpf(_shown_money, Wallet.money, 1.0 - exp(-COUNTER_SPEED * delta))
	if absf(_shown_money - Wallet.money) < 0.005:
		_shown_money = Wallet.money
	_money.text = Wallet.format(_shown_money)

	_recent_timer -= delta
	if _recent_timer > 0.0:
		_gain.text = "+" + Wallet.format(_recent)
		_gain.modulate.a = clampf(_recent_timer / GAIN_FADE, 0.0, 1.0)
	else:
		_recent = 0.0
		_gain.text = ""


## The most useful line for right now: what E would do, else what the hands are doing.
func _current_hint() -> String:
	if _player == null:
		return ""
	for line in [_player.interact.get_prompt(), _player.grab.hint, _player.torch.hint]:
		if line != "":
			return line
	return ""


func _describe_target() -> String:
	if _player == null:
		return ""
	var grab := _player.grab
	if grab.is_holding():
		return "Holding %s  ·  %.1f kg  ·  %s   [release RMB to drop, swing to throw]" % [
			grab.held.get_display_name(), grab.held.mass, _worth(grab.held)]
	var body := grab.looked_at
	if body == null:
		return ""
	if body.freeze:
		return "%s  ·  %s of scrap  ·  fixed in place" % [body.get_display_name(), _worth(body)]
	var danger := "  ·  explosive!" if Hazard.find_on(body) != null else ""
	var action := "[hold RMB]"
	if not grab.can_drag(body):
		action = "too heavy to move - cut it"
	elif not grab.can_lift(body):
		action = "[hold RMB to drag]  too heavy to lift"
	return "%s  ·  %.1f kg  ·  %s%s   %s%s" % [
		body.get_display_name(), body.mass, _worth(body), danger, action, _describe_parts(body)]


func _worth(body: VoxelBody) -> String:
	return Wallet.format(Wallet.sale_price(Appraisal.melt_value(body)))


## Second line listing the parts inside: their names while still inside, their condition and
## bin price once cut free.
func _describe_parts(body: VoxelBody) -> String:
	var lines := PackedStringArray()
	var parts := Appraisal.parts(body)
	if not Appraisal.is_salvaged(body):
		for condition in parts:
			if condition.is_intact_enough():
				lines.append(condition.part.display_name)
		return "" if lines.is_empty() else "\ninside: " + ", ".join(lines) + "  - cut them free"
	for condition in parts:
		var price := condition.price()
		if price > 0.0:
			lines.append("%s %s" % [condition.describe(), Wallet.format(Wallet.sale_price(price))])
		else:
			lines.append("%s wrecked" % condition.describe())
	return "" if lines.is_empty() else "\n" + "  ·  ".join(lines)


func _describe_goal() -> String:
	var next := Upgrades.cheapest()
	if next == null:
		_goal.modulate = Color.WHITE
		return "All upgrades bought"
	var cost := Upgrades.get_cost(next.id)
	if Wallet.can_afford(cost):
		var flash := 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.008)
		_goal.modulate = READY_COLOR * flash
		return "Upgrade ready: %s  %s   [Tab]" % [next.display_name, Wallet.format(cost)]
	_goal.modulate = Color.WHITE
	return "Next: %s  %s / %s   [Tab]" % [next.display_name, Wallet.format(Wallet.money), Wallet.format(cost)]
