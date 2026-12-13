class_name UpgradeSchematic
extends Control
## An exploded wireframe drawing of a tool on a terminal screen. Its parts that take upgrades
## are hotspots: hover one and it is hatched, click it and it fills (selected); each shows its
## name and level pips. Plain parts (a tank, a hose) are just outline. A part can wait for
## something before it is drawn at all (`shown`), so the drawing fills out as the game opens up.
## Drawn in a DESIGN_SIZE space, fitted into the control.

signal part_selected(upgrade_id: StringName)

const DESIGN_SIZE := Vector2(480.0, 380.0)
const HATCH_SPACING := 7.0
const PIP_SIZE := 9.0
const LINE := Color(1.0, 0.72, 0.28)
const BRIGHT := Color(1.0, 0.88, 0.6)
const DIM := Color(0.55, 0.38, 0.14)
const FILL := Color(1.0, 0.72, 0.28, 0.55)

var parts: Array[Part] = []
var selected: StringName = &""
var _hovered: StringName = &""


## The schematic for a tab ("torch", "grab", "crucible", "trade").
static func parts_for(tab: String) -> Array[Part]:
	var out: Array[Part] = []
	match tab:
		"torch":
			out.append(Part.make("Gas tank", &"", [_chamfer(40, 190, 74, 150, 16)], Vector2.ZERO))
			out.append(Part.make("Regulator", UpgradeId.TORCH_POWER, [_rect(56, 150, 42, 32), _circle(Vector2(77, 128), 15)], Vector2(20, 98)))
			out.append(Part.make("Hose", &"", [], Vector2.ZERO, [PackedVector2Array([Vector2(98, 166), Vector2(150, 166), Vector2(170, 128), Vector2(215, 128)])]))
			out.append(Part.make("Mixing head", UpgradeId.FLAME_WIDTH, [_rect(215, 114, 52, 30)], Vector2(205, 92)))
			out.append(Part.make("Handle", &"", [_chamfer(267, 120, 120, 18, 5)], Vector2.ZERO))
			out.append(Part.make("Nozzle", UpgradeId.TORCH_RANGE, [PackedVector2Array([Vector2(387, 121), Vector2(440, 125), Vector2(440, 133), Vector2(387, 137)])], Vector2(380, 152)))
		"grab":
			out.append(Part.make("Shoulder mount", &"", [_chamfer(60, 150, 70, 70, 12)], Vector2.ZERO))
			out.append(Part.make("Arm", &"", [_rect(130, 172, 150, 26)], Vector2.ZERO))
			out.append(Part.make("Grip servo", UpgradeId.CARRY_STRENGTH, [_circle(Vector2(300, 185), 30)], Vector2(250, 230)))
			out.append(Part.make("Claw", &"", [PackedVector2Array([Vector2(330, 165), Vector2(400, 140), Vector2(410, 152), Vector2(345, 180)]), PackedVector2Array([Vector2(330, 205), Vector2(400, 230), Vector2(410, 218), Vector2(345, 190)])], Vector2.ZERO))
		"crucible":
			out.append(Part.make("Pot", &"", [PackedVector2Array([Vector2(130, 100), Vector2(330, 100), Vector2(310, 250), Vector2(150, 250)])], Vector2.ZERO))
			out.append(Part.make("Burner", UpgradeId.CRUCIBLE_HEAT, [_rect(150, 262, 160, 30)], Vector2(150, 306)))
			out.append(Part.make("Bead collector", UpgradeId.SLAG_RECOVERY, [_chamfer(360, 200, 80, 50, 8)], Vector2(350, 262)))
		"trade":
			out.append(Part.make("Clipboard", &"", [_chamfer(150, 70, 180, 250, 10)], Vector2.ZERO))
			out.append(Part.make("Buyer contract", UpgradeId.SCRAP_PRICE, [_rect(168, 100, 144, 200)], Vector2(150, 330)))
	return out


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_exited.connect(func() -> void: _set_hovered(&""))
	Upgrades.changed.connect(func(_id: StringName) -> void: queue_redraw())


func set_parts(new_parts: Array[Part]) -> void:
	parts = new_parts
	_hovered = &""
	queue_redraw()


## Upgrade ids of the hotspots drawn now, in order.
func get_hotspots() -> Array[StringName]:
	var out: Array[StringName] = []
	for part in parts:
		if part.upgrade_id != &"" and part.is_shown():
			out.append(part.upgrade_id)
	return out


func select(upgrade_id: StringName) -> void:
	selected = upgrade_id
	queue_redraw()
	part_selected.emit(upgrade_id)


## Where a hotspot's middle is, in this control's local space (Vector2.INF if none).
func get_part_position(upgrade_id: StringName) -> Vector2:
	for part in parts:
		if part.upgrade_id == upgrade_id and not part.shapes.is_empty():
			var sum := Vector2.ZERO
			for point in part.shapes[0]:
				sum += point
			return _to_local(sum / part.shapes[0].size())
	return Vector2.INF


func _gui_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		_set_hovered(_part_at(motion.position))
	var button := event as InputEventMouseButton
	if button != null and button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
		var hit := _part_at(button.position)
		if hit != &"":
			select(hit)
			accept_event()


func _draw() -> void:
	var font := get_theme_default_font()
	for part in parts:
		if not part.is_shown():
			continue
		var hotspot := part.upgrade_id != &""
		var is_selected := hotspot and part.upgrade_id == selected
		for shape in part.shapes:
			var poly := _to_local_all(shape)
			if is_selected:
				draw_colored_polygon(poly, FILL)
			elif hotspot and part.upgrade_id == _hovered:
				_hatch(poly)
			var closed := poly.duplicate()
			closed.append(poly[0])
			draw_polyline(closed, BRIGHT if is_selected else (LINE if hotspot else DIM), 2.0 if hotspot else 1.5, true)
		for line in part.lines:
			draw_polyline(_to_local_all(line), DIM, 2.0, true)
		if hotspot:
			var def := Upgrades.get_def(part.upgrade_id)
			var at := _to_local(part.label_at)
			draw_string(font, at + Vector2(0, 16), part.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, BRIGHT if is_selected else LINE)
			_pips(at + Vector2(0, 24), Upgrades.get_level(part.upgrade_id), def.max_level if def != null else 0)


func _pips(at: Vector2, level: int, max_level: int) -> void:
	for i in max_level:
		var box := Rect2(at + Vector2(i * (PIP_SIZE + 3.0), 0.0), Vector2.ONE * PIP_SIZE)
		if i < level:
			draw_rect(box, LINE)
		else:
			draw_rect(box, DIM, false, 1.0)


## Diagonal lines clipped to the shape.
func _hatch(poly: PackedVector2Array) -> void:
	var box := Rect2(poly[0], Vector2.ZERO)
	for point in poly:
		box = box.expand(point)
	var x := box.position.x - box.size.y
	while x < box.end.x:
		var line := PackedVector2Array([Vector2(x, box.end.y), Vector2(x + box.size.y, box.position.y)])
		for piece in Geometry2D.intersect_polyline_with_polygon(line, poly):
			draw_polyline(piece, LINE, 1.0, true)
		x += HATCH_SPACING


func _part_at(local: Vector2) -> StringName:
	var point := _to_design(local)
	for i in range(parts.size() - 1, -1, -1):
		var part := parts[i]
		if part.upgrade_id == &"" or not part.is_shown():
			continue
		for shape in part.shapes:
			if Geometry2D.is_point_in_polygon(point, shape):
				return part.upgrade_id
	return &""


func _set_hovered(upgrade_id: StringName) -> void:
	if upgrade_id != _hovered:
		_hovered = upgrade_id
		queue_redraw()


func _fit() -> Transform2D:
	var scale_by := minf(size.x / DESIGN_SIZE.x, size.y / DESIGN_SIZE.y)
	var offset := (size - DESIGN_SIZE * scale_by) * 0.5
	return Transform2D(0.0, Vector2.ONE * scale_by, 0.0, offset)


func _to_local(point: Vector2) -> Vector2:
	return _fit() * point


func _to_local_all(points: PackedVector2Array) -> PackedVector2Array:
	return _fit() * points


func _to_design(local: Vector2) -> Vector2:
	return _fit().affine_inverse() * local


static func _rect(x: float, y: float, w: float, h: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)])


static func _chamfer(x: float, y: float, w: float, h: float, c: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x + c, y), Vector2(x + w - c, y), Vector2(x + w, y + c), Vector2(x + w, y + h - c),
			Vector2(x + w - c, y + h), Vector2(x + c, y + h), Vector2(x, y + h - c), Vector2(x, y + c)])


static func _circle(centre: Vector2, radius: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 20:
		out.append(centre + Vector2.from_angle(i * TAU / 20.0) * radius)
	return out


## One part of a schematic: outline shapes and lines (design space), and, for a hotspot, the
## upgrade it stands for and where its label and pips go.
class Part:
	var name := ""
	var upgrade_id: StringName = &""
	var shapes: Array[PackedVector2Array] = []
	var lines: Array[PackedVector2Array] = []
	var label_at := Vector2.ZERO
	## Drawn only while this returns true (e.g. once a feature is unlocked); empty: always.
	var shown := Callable()

	static func make(p_name: String, p_id: StringName, p_shapes: Array, p_label_at: Vector2, p_lines: Array = []) -> Part:
		var part := Part.new()
		part.name = p_name
		part.upgrade_id = p_id
		part.shapes.assign(p_shapes)
		part.lines.assign(p_lines)
		part.label_at = p_label_at
		return part

	func is_shown() -> bool:
		return not shown.is_valid() or shown.call()
