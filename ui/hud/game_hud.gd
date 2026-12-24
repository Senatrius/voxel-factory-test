class_name GameHud
extends CanvasLayer
## Player-facing HUD: recent gains, what the crosshair is on and what it is worth, and tool
## hints. Money and upgrades live on terminal screens in the world (WorldScreen), not here; while
## the player points at a screen its own cursor replaces the crosshair.
## Layout and styles live in game_hud.tscn and the game theme; this script fills in the text.

## Seconds the "+$" line stays after the last income, and how long it fades.
const GAIN_HOLD := 1.6
const GAIN_FADE := 0.5
## Seconds a notice (a new torch tip) stays, and how long it fades.
const NOTICE_HOLD := 5.0
const NOTICE_FADE := 0.6
## Seconds "Game saved" stays.
const SAVED_HOLD := 2.0

var _player: Player
var _recent := 0.0
var _recent_timer := 0.0
var _notice_timer := 0.0

@onready var _gain: Label = %Gain
@onready var _crosshair: Label = %Crosshair
@onready var _target: Label = %Target
@onready var _hint: Label = %Hint
@onready var _scanner: Label = %Scanner
@onready var _notice: Label = %Notice
@onready var _charges: Label = %Charges
@onready var _controls: Label = %Controls
@onready var _controls_text := _controls.text


func _ready() -> void:
	Wallet.earned.connect(_on_earned)
	Unlocks.granted.connect(_on_unlocked)
	Tickets.picked_up.connect(_on_ticket_picked_up)
	Tickets.inserted.connect(_on_ticket_inserted)
	SaveGame.saved.connect(_on_saved)
	SaveGame.problem.connect(show_notice)
	Unlocks.revoked.connect(func(_id: StringName) -> void: _update_controls())
	_update_controls()
	_notice.text = ""
	var problem := SaveGame.take_problem()
	if not problem.is_empty():
		show_notice(problem)


func _process(delta: float) -> void:
	if _player == null:
		_player = get_tree().get_first_node_in_group(Player.GROUP) as Player
	_update_gain(delta)
	_update_notice(delta)
	var pointing := _player != null and _player.pointer.is_pointing()
	_crosshair.visible = not pointing
	_target.text = "" if pointing else _describe_target()
	_hint.text = _current_hint()
	_update_scanner()
	_charges.text = _describe_charges()


func _update_scanner() -> void:
	var scanner := _player.scanner if _player != null else null
	_scanner.visible = scanner != null and scanner.active
	if _scanner.visible:
		var mode := scanner.get_mode()
		_scanner.text = "SCANNER  ·  %s      R next mode   Tab put away" % (mode.display_name.to_upper() if mode != null else "-")


func _on_earned(amount: float, _world_position: Vector3) -> void:
	_recent += amount
	_recent_timer = GAIN_HOLD


## A line at the top for a moment: "New torch tip: Wide nozzle  ·  R switches tips".
func show_notice(text: String, seconds := NOTICE_HOLD) -> void:
	_notice.text = text
	_notice_timer = seconds
	_notice.modulate.a = 1.0


## Not over something more interesting.
func _on_saved(automatic: bool) -> void:
	if get_notice().is_empty():
		show_notice("Autosaved" if automatic else "Game saved", SAVED_HOLD)


func get_notice() -> String:
	return _notice.text if _notice_timer > 0.0 else ""


## The line of keys, with the scanner's once there is one.
func _update_controls() -> void:
	_controls.text = _controls_text + ("   Tab scanner" if Unlocks.has(UnlockId.SCANNER) else "")


func _on_unlocked(id: StringName) -> void:
	_update_controls()
	if _player == null:
		return
	for tip in _player.torch.tips:
		if tip.unlock == id:
			show_notice("New torch tip: %s  ·  R switches tips" % tip.display_name)
			return
	if id == UnlockId.SCANNER:
		show_notice("Scanner ready  ·  Tab takes it out")
		return
	for mode in _player.scanner.get_modes():
		if mode.unlock == id:
			show_notice("New scanner mode: %s  ·  R switches modes" % mode.display_name)
			return
	for boost in Upgrades.catalog.boosts:
		if boost.unlock == id:
			show_notice(boost.label)
			return


func _on_ticket_picked_up(blueprint: Blueprint) -> void:
	show_notice("Blueprint ticket: %s  ·  feed it to the fabricator's console" % blueprint.display_name)


func _on_ticket_inserted(blueprint: Blueprint) -> void:
	show_notice("New blueprint: %s" % blueprint.display_name)


func _update_notice(delta: float) -> void:
	if _notice_timer <= 0.0:
		return
	_notice_timer -= delta
	_notice.modulate.a = clampf(_notice_timer / NOTICE_FADE, 0.0, 1.0)
	if _notice_timer <= 0.0:
		_notice.text = ""


func _update_gain(delta: float) -> void:
	_recent_timer -= delta
	if _recent_timer > 0.0:
		_gain.text = "+" + Wallet.format(_recent)
		_gain.modulate.a = clampf(_recent_timer / GAIN_FADE, 0.0, 1.0)
	else:
		_recent = 0.0
		_gain.text = ""


## "Grenade x4   G throw   X next", while there are any.
func _describe_charges() -> String:
	if _player == null or _player.thrower.is_empty():
		return ""
	var kind := _player.thrower.get_selected()
	return "%s  x%d      G throw   X next" % [kind.display_name, _player.thrower.get_count(kind)]


## The most useful line for right now: what E would do, else what the hands are doing.
func _current_hint() -> String:
	if _player == null:
		return ""
	for line in [_player.interact.get_prompt(), _player.climber.hint, _player.grab.hint, _player.torch.hint]:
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
	if body.indestructible:
		return body.get_display_name()
	if body.freeze:
		return "%s  ·  %s  ·  fixed in place" % [body.get_display_name(), _worth(body)]
	var danger := "  ·  explosive!" if Hazard.find_on(body) != null else ""
	var action := "[hold RMB]"
	if not grab.can_drag(body):
		action = "too heavy to move - cut it"
	elif not grab.can_lift(body):
		action = "[hold RMB to drag]  too heavy to lift"
	return "%s  ·  %.1f kg  ·  %s%s   %s%s" % [
		body.get_display_name(), body.mass, _worth(body), danger, action, _describe_parts(body)]


func _worth(body: VoxelBody) -> String:
	return "%s slag" % Slag.format_amount(Appraisal.slag_in(body))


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
