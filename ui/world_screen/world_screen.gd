class_name WorldScreen
extends Node3D
## A flat screen in the world that shows a Control scene, like the GUI screens in Doom 3. The
## content renders into a SubViewport whose texture is drawn on a quad; a ScreenPointer (the
## player looking at it) turns where it points into mouse events for the content, so buttons,
## lists and scroll bars inside work as they would in a normal menu. The cursor is drawn on the
## screen itself.
##
## The screen faces +Z and is centred on this node. Content is laid out for `resolution` pixels;
## keep text large enough to read at arm's length (about 20 px and up at 800x600).
##
## `powered` switches it on and off (a ScreenDevice does that from the power network): off, it is
## dark glass that can't be pointed at, and its content stops rendering.

## It comes on, with the power-on effect.
signal turned_on

const GROUP := &"world_screen"
const SHADER := preload("res://ui/world_screen/world_screen.gdshader")

## Control scene shown on the screen. Its root fills the screen.
@export var content: PackedScene
## Visible size in meters.
@export var screen_size := Vector2(0.56, 0.42)
## Pixel size of the content. Keep the aspect of screen_size.
@export var resolution := Vector2i(800, 600)
## Past this distance from the camera the picture stops updating (the last frame stays up):
## text is unreadable from there anyway.
@export var max_update_distance := 12.0
## Physics layer of the hit area that ScreenPointer aims at. Only rays look for it.
@export_flags_3d_physics var hit_layer := PhysicsLayers.SCREENS
## Seconds the picture takes to open up when power comes, and to collapse when it goes.
@export var power_on_time := 0.45
@export var power_off_time := 0.2
## A single-colour tube: the picture shows in shades of this colour. White: as drawn.
@export var phosphor := Color.WHITE

## Whether the screen is on. Setting it plays the power on/off effect (see set_powered).
var powered: bool:
	get:
		return _powered
	set(value):
		set_powered(value)

## The instanced content, or null without content.
var content_root: Control

## Where the pointer is on the content (pixels), or off-screen.
var _pointer_position := Vector2(-1.0, -1.0)
var _buttons: int = 0
var _powered := true
var _material := ShaderMaterial.new()
## Shown power level, 0..1 (animated towards powered).
var _power_level := 1.0
var _power_tween: Tween

@onready var _viewport: SubViewport = $Viewport
@onready var _surface: MeshInstance3D = $Surface
@onready var _hit: Area3D = $Hit
@onready var _hit_shape: CollisionShape3D = $Hit/Shape
@onready var _cursor: ScreenCursor = $Viewport/CursorLayer/Cursor


func _ready() -> void:
	add_to_group(GROUP)
	_viewport.size = resolution
	if content != null:
		content_root = content.instantiate()
		_viewport.add_child(content_root)
		_viewport.move_child(content_root, 0)
		content_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var quad := QuadMesh.new()
	quad.size = screen_size
	_surface.mesh = quad
	_material.shader = SHADER
	_material.set_shader_parameter(&"content", _viewport.get_texture())
	_material.set_shader_parameter(&"resolution", Vector2(resolution))
	_material.set_shader_parameter(&"phosphor", phosphor)
	_material.set_shader_parameter(&"monochrome", phosphor != Color.WHITE)
	_surface.material_override = _material

	var box := BoxShape3D.new()
	box.size = Vector3(screen_size.x, screen_size.y, 0.01)
	_hit_shape.shape = box
	_hit_shape.position = Vector3(0.0, 0.0, -0.004)
	_hit.collision_layer = hit_layer
	_cursor.visible = false
	_apply_power(false)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var near := camera != null and camera.global_position.distance_to(global_position) <= max_update_distance
	var showing := _power_level > 0.0
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if near and showing else SubViewport.UPDATE_DISABLED


## Turns the screen on or off; animate false skips the power on/off effect.
func set_powered(value: bool, animate := true) -> void:
	if value == _powered and (animate or _power_level == (1.0 if value else 0.0)):
		return
	_powered = value
	if is_node_ready():
		_apply_power(animate)


## Shown power level, 0 (dark) to 1 (fully on); between while switching.
func get_power_level() -> float:
	return _power_level


## The WorldScreen whose content `node` is part of, or null.
static func of(node: Node) -> WorldScreen:
	var viewport := node.get_viewport()
	return viewport.get_parent() as WorldScreen if viewport != null else null


## The node in `group` nearest this screen within max_distance (meters), or null: how a
## machine's screen finds its machine (the parts bin beside its console).
func find_nearest(group: StringName, max_distance := 4.0) -> Node3D:
	var best: Node3D = null
	var best_distance := max_distance
	for node in get_tree().get_nodes_in_group(group):
		var spatial := node as Node3D
		if spatial == null:
			continue
		var distance := spatial.global_position.distance_to(global_position)
		if distance <= best_distance:
			best = spatial
			best_distance = distance
	return best


## The point on the screen (0..1 from the top left corner) under a world position on its plane.
func world_to_uv(world_point: Vector3) -> Vector2:
	var local := to_local(world_point)
	return Vector2(local.x / screen_size.x + 0.5, 0.5 - local.y / screen_size.y)


## World position of a point on the screen (0..1 from the top left corner).
func uv_to_world(uv: Vector2) -> Vector3:
	return to_global(Vector3((uv.x - 0.5) * screen_size.x, (0.5 - uv.y) * screen_size.y, 0.0))


## Where a ray meets the screen's plane, as uv (may lie outside 0..1). Vector2(INF, INF) when the
## ray runs along the plane or away from it.
func ray_to_uv(from: Vector3, direction: Vector3) -> Vector2:
	var plane := Plane(global_basis.z.normalized(), global_position)
	var hit: Variant = plane.intersects_ray(from, direction)
	if hit == null:
		return Vector2(INF, INF)
	return world_to_uv(hit)


## Position of a point on the content (pixels) as uv.
func pixel_to_uv(pixel: Vector2) -> Vector2:
	return pixel / Vector2(resolution)


func is_pointed_at() -> bool:
	return _cursor.visible


func pointer_enter() -> void:
	_viewport.notify_mouse_entered()
	_cursor.visible = true


## Moves the pointer to uv (0..1 from the top left corner).
func pointer_move(uv: Vector2) -> void:
	var pixel := uv.clamp(Vector2.ZERO, Vector2.ONE) * Vector2(resolution)
	if pixel.distance_squared_to(_pointer_position) < 0.01:
		return
	var motion := InputEventMouseMotion.new()
	motion.position = pixel
	motion.global_position = pixel
	motion.relative = pixel - _pointer_position if _pointer_position.x >= 0.0 else Vector2.ZERO
	motion.button_mask = _buttons
	_pointer_position = pixel
	_cursor.position = pixel
	_viewport.push_input(motion, true)


## Presses or releases a mouse button at the pointer.
func pointer_button(button: MouseButton, pressed: bool) -> void:
	var mask := 1 << (button - 1)
	_buttons = (_buttons | mask) if pressed else (_buttons & ~mask)
	var click := InputEventMouseButton.new()
	click.button_index = button
	click.pressed = pressed
	click.position = _pointer_position
	click.global_position = _pointer_position
	click.button_mask = _buttons
	_viewport.push_input(click, true)


## One notch of the mouse wheel at the pointer.
func pointer_wheel(up: bool) -> void:
	var button := MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	pointer_button(button, true)
	pointer_button(button, false)


func _apply_power(animate: bool) -> void:
	# Can't be pointed at while off; the pointer lets go on its next check.
	_hit_shape.disabled = not _powered
	if _power_tween != null:
		_power_tween.kill()
	var target := 1.0 if _powered else 0.0
	if not animate:
		_set_power_level(target)
		return
	var duration := (power_on_time if _powered else power_off_time) * absf(target - _power_level)
	if _powered:
		turned_on.emit()
	_power_tween = create_tween()
	_power_tween.tween_method(_set_power_level, _power_level, target, duration)


func _set_power_level(value: float) -> void:
	_power_level = value
	_material.set_shader_parameter(&"power", value)


func pointer_exit() -> void:
	for button in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
		if _buttons & (1 << (button - 1)):
			pointer_button(button, false)
	_viewport.notify_mouse_exited()
	_cursor.visible = false
	_pointer_position = Vector2(-1.0, -1.0)
