class_name FabricatorTerminal
extends PanelContainer
## Content of the fabricator's console: slag in stock, the blueprints (choosing one shows its
## ghost on the plate), what the chosen one costs and how long it takes, the build's progress,
## and Build / Cancel. Finds the nearest Fabricator to its screen.
##
## While the fabricator is a wreck it is the repair page instead: the sections with what they
## cost, how far each one is, and Rebuild / Pause. The screen restarts when it is whole.

## How far the fabricator may be from the screen (meters).
const FABRICATOR_REACH := 4.0
## Seconds between updates of the readings.
const UPDATE_INTERVAL := 0.1
## Seconds the screen is dark when the fabricator comes back to life.
const RESTART_SECONDS := 1.2

var fabricator: Fabricator
var _timer := 0.0
# What the list was made for: rows are rebuilt only when this changes, so a button isn't
# replaced under the cursor in the middle of a click.
var _shown_key := ""
var _group := ButtonGroup.new()

@onready var _slag: Label = %Slag
@onready var _rows: VBoxContainer = %Rows
@onready var _name: Label = %Name
@onready var _description: Label = %Description
@onready var _cost: Label = %Cost
@onready var _time: Label = %Time
@onready var _status: Label = %Status
@onready var _build: Button = %Build
@onready var _cancel: Button = %Cancel


func _ready() -> void:
	_group.allow_unpress = false
	_build.pressed.connect(_on_build)
	_cancel.pressed.connect(_on_cancel)
	_refresh()


func _process(delta: float) -> void:
	if fabricator == null:
		var screen := WorldScreen.of(self)
		if screen != null and screen.is_inside_tree():
			fabricator = screen.find_nearest(Fabricator.GROUP, FABRICATOR_REACH) as Fabricator
			if fabricator != null and not fabricator.is_operational():
				fabricator.became_operational.connect(_restart_screen)
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = UPDATE_INTERVAL
	_refresh()


## The list button for a blueprint (for tests), or null.
func get_blueprint_button(blueprint: Blueprint) -> Button:
	for row in _rows.get_children():
		if row.get_meta(&"blueprint", null) == blueprint:
			return row as Button
	return null


func get_build_button() -> Button:
	return _build


func get_cancel_button() -> Button:
	return _cancel


func get_status_text() -> String:
	return _status.text


func get_cost_text() -> String:
	return _cost.text


func _on_build() -> void:
	if fabricator == null:
		return
	if fabricator.is_operational():
		fabricator.start()
	else:
		fabricator.get_restoration().running = true


func _on_cancel() -> void:
	if fabricator == null:
		return
	if fabricator.is_operational():
		fabricator.cancel()
	else:
		fabricator.get_restoration().running = false


## Off and on again: the CRT shows the machine is live.
func _restart_screen() -> void:
	var screen := WorldScreen.of(self)
	if screen == null or not screen.powered:
		return
	screen.set_powered(false)
	var tween := create_tween()
	tween.tween_interval(RESTART_SECONDS)
	tween.tween_callback(func() -> void: screen.set_powered(fabricator.powered))


func _refresh() -> void:
	if not is_node_ready():
		return
	_slag.text = "SLAG %s" % Slag.format_amount(Slag.amount)
	if fabricator != null and not fabricator.is_operational():
		_refresh_repairs(fabricator.get_restoration())
		return
	_build.text = "BUILD"
	_cancel.text = "CANCEL"
	_update_rows()
	var blueprint := fabricator.get_blueprint() if fabricator != null else null
	if fabricator == null:
		_show_details(null)
		_status.text = "No fabricator in reach."
		_build.disabled = true
		_cancel.disabled = true
		return
	_show_details(blueprint)
	_status.text = fabricator.get_status()
	if not Tickets.get_carried().is_empty() and fabricator.state in [Fabricator.State.IDLE, Fabricator.State.PREVIEW]:
		_status.text = "Ticket reader ready: insert your ticket."
	var state := fabricator.state
	_build.disabled = state != Fabricator.State.PREVIEW or blueprint == null or not blueprint.is_available()
	_cancel.disabled = state != Fabricator.State.BUILDING
	_build.visible = state != Fabricator.State.BUILDING
	_cancel.visible = state == Fabricator.State.BUILDING
	if state == Fabricator.State.BUILDING:
		var built := fabricator.get_built_count()
		_cost.text = "Slag  %s / %s" % [Slag.format(built), Slag.format(blueprint.get_slag_cost())]
		_time.text = "Time left  %s" % _format_time(fabricator.get_time_left())


## The repair page.
func _refresh_repairs(restoration: Restoration) -> void:
	var key := "repairs:%d" % restoration.current
	if key != _shown_key:
		_shown_key = key
		for row in _rows.get_children():
			row.queue_free()
		for i in restoration.sections.size():
			_rows.add_child(_make_repair_row(restoration, i))
	var section := restoration.get_section()
	_build.text = "REBUILD"
	_cancel.text = "PAUSE"
	_build.visible = not restoration.running
	_cancel.visible = restoration.running
	_build.disabled = section == null
	_cancel.disabled = section == null
	_status.text = fabricator.get_status()
	if section == null:
		_name.text = "All sections in place"
		_description.text = "Stand clear of the gantry."
		_cost.text = ""
		_time.text = ""
		return
	_name.text = section.title
	_description.text = section.description
	_cost.text = "Needs  %s slag" % Slag.format(restoration.get_slag_left())
	_time.text = "Done  %d%%" % floori(restoration.get_progress(restoration.current) * 100.0)


func _make_repair_row(restoration: Restoration, index: int) -> Label:
	var row := Label.new()
	var done := index < restoration.current
	row.theme_type_variation = &"TerminalText" if index == restoration.current else &"TerminalDim"
	row.text = "%s %s" % ["[x]" if done else "[ ]", restoration.sections[index].title]
	row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return row


func _show_details(blueprint: Blueprint) -> void:
	if blueprint == null:
		_name.text = "No blueprint chosen"
		_description.text = "Pick one on the left to see it on the plate."
		_cost.text = ""
		_time.text = ""
		return
	_name.text = blueprint.display_name
	_description.text = blueprint.description
	var cost := blueprint.get_slag_cost()
	var short := maxi(0, ceili(cost - Slag.amount - Slag.TOLERANCE))
	_cost.text = "Cost  %s slag  (1 per voxel)" % Slag.format(cost)
	if short > 0 and blueprint.is_available():
		_cost.text += "   ·   %s short" % Slag.format(short)
	_time.text = "Build time  %s" % _format_time(blueprint.get_build_seconds(fabricator.seconds_per_voxel))


func _update_rows() -> void:
	var blueprints: Array[Blueprint] = []
	if fabricator != null:
		blueprints = fabricator.get_known_blueprints()
	var key := ""
	for blueprint in blueprints:
		key += "%d:%s;" % [blueprint.get_instance_id(), blueprint.get_unavailable_reason()]
	var locked := fabricator == null or fabricator.state == Fabricator.State.BUILDING \
			or fabricator.state == Fabricator.State.DONE
	key += str(locked)
	if key != _shown_key:
		_shown_key = key
		for row in _rows.get_children():
			row.queue_free()
		for blueprint in blueprints:
			_rows.add_child(_make_row(blueprint, locked))
	var chosen := fabricator.get_blueprint() if fabricator != null else null
	for row in _rows.get_children():
		if row.is_queued_for_deletion() or not row is Button:
			continue
		(row as Button).set_pressed_no_signal(row.get_meta(&"blueprint") == chosen)


func _make_row(blueprint: Blueprint, locked: bool) -> Button:
	var button := Button.new()
	button.theme_type_variation = &"TerminalButton"
	button.toggle_mode = true
	button.button_group = _group
	button.focus_mode = Control.FOCUS_NONE
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size = Vector2(0, 44)
	var reason := blueprint.get_unavailable_reason()
	var cost := reason if reason != "" else "%s slag" % Slag.format(blueprint.get_slag_cost())
	button.text = "%s   %s" % [blueprint.display_name, cost]
	button.disabled = locked
	button.set_meta(&"blueprint", blueprint)
	button.pressed.connect(func() -> void: if fabricator != null: fabricator.select(blueprint))
	return button


static func _format_time(seconds: float) -> String:
	var s := ceili(seconds)
	@warning_ignore("integer_division")
	return "%d:%02d" % [s / 60, s % 60]
