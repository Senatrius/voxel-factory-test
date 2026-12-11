class_name ScreenCursor
extends Control
## The arrow cursor a WorldScreen draws over its content. Its position is the tip of the arrow.

## Arrow height in pixels of the screen content.
@export var arrow_size := 40.0
@export var fill_color := Color(1.0, 1.0, 0.94)
@export var outline_color := Color(0.05, 0.04, 0.03)
@export var outline_width := 3.0

## The arrow's outline, tip at (0, 0), for a size of 1.
const _SHAPE: PackedVector2Array = [
	Vector2(0.0, 0.0), Vector2(0.0, 0.78), Vector2(0.2, 0.6), Vector2(0.33, 0.9),
	Vector2(0.45, 0.85), Vector2(0.32, 0.56), Vector2(0.58, 0.56),
]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var points := PackedVector2Array()
	for point in _SHAPE:
		points.append(point * arrow_size)
	draw_colored_polygon(points, fill_color)
	points.append(points[0])
	draw_polyline(points, outline_color, outline_width, true)
