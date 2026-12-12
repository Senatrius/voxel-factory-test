class_name ScreenPointer
extends Node3D
## Uses WorldScreens by looking at them: the screen's cursor sits where the view points, the
## torch button clicks (the TorchTool stays off meanwhile) and the mouse wheel scrolls. Sits
## under the camera and looks along -Z.
##
## A press that starts on a screen keeps going to that screen until it is released, even if the
## view leaves the screen (dragging a scroll bar past its end), so a press is never cut in half.
## A press that started elsewhere (the torch was already burning) never clicks a screen.
##
## Which screen is under the view is found with a physics ray, so walls and held things in front
## of a screen block it. Where on the screen is worked out every frame from the camera, so the
## cursor moves as smoothly as the view.

## How far away screens can be used (meters).
@export var reach := 1.6
## Mouse look sensitivity while pointing at a screen, relative to normal: lower makes the cursor
## steadier on small buttons.
@export_range(0.05, 1.0, 0.05) var look_sensitivity := 0.6
## Layers that hide a screen behind them (the world, props, held things).
@export_flags_3d_physics var collision_mask := PhysicsLayers.WORLD
## Layer of the screens' hit areas (WorldScreen.hit_layer).
@export_flags_3d_physics var screen_layer := PhysicsLayers.SCREENS
## Body ignored by the ray, usually the player.
@export var ignore: CollisionObject3D
## While this holds something the wheel belongs to it (closer and further), not to the screen.
@export var grab: GrabTool

## The screen being used (under the view, or keeping a press), or null.
var screen: WorldScreen

## The screen under the view as of the last physics step.
var _under_view: WorldScreen
## A press started on `screen` and isn't released yet.
var _pressing := false


func is_pointing() -> bool:
	return screen != null


## Multiplier for mouse look (look_sensitivity while pointing at a screen).
func get_look_scale() -> float:
	return look_sensitivity if is_pointing() else 1.0


func _physics_process(_delta: float) -> void:
	_under_view = _cast()


func _process(_delta: float) -> void:
	if screen != null and not is_instance_valid(screen):
		screen = null
		_pressing = false
	elif screen != null and not screen.powered:
		# Switched off under the cursor, even mid-press.
		screen.pointer_exit()
		screen = null
		_pressing = false
	if not _pressing and _under_view != screen:
		if screen != null:
			screen.pointer_exit()
		screen = _under_view if is_instance_valid(_under_view) else null
		if screen != null:
			screen.pointer_enter()
	if screen != null:
		var uv := screen.ray_to_uv(global_position, -global_basis.z)
		if uv.is_finite():
			screen.pointer_move(uv)


func _exit_tree() -> void:
	if is_instance_valid(screen):
		screen.pointer_exit()
	screen = null
	_pressing = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(InputActions.TORCH):
		if screen != null and not _pressing:
			_pressing = true
			screen.pointer_button(MOUSE_BUTTON_LEFT, true)
			get_viewport().set_input_as_handled()
	elif event.is_action_released(InputActions.TORCH):
		if _pressing:
			_pressing = false
			if is_instance_valid(screen):
				screen.pointer_button(MOUSE_BUTTON_LEFT, false)
			get_viewport().set_input_as_handled()
	elif screen != null and (grab == null or not grab.is_holding()):
		var up := event.is_action_pressed(InputActions.HOLD_CLOSER)
		if up or event.is_action_pressed(InputActions.HOLD_FURTHER):
			screen.pointer_wheel(up)
			get_viewport().set_input_as_handled()


## The screen under the view within reach, unless something is in front of it.
func _cast() -> WorldScreen:
	var from := global_position
	var exclude: Array[RID] = []
	if ignore != null:
		exclude.append(ignore.get_rid())
	var ray := PhysicsRayQueryParameters3D.create(from, from - global_basis.z * reach,
			collision_mask | screen_layer, exclude)
	ray.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		return null
	var area := hit.collider as Area3D
	return area.get_parent() as WorldScreen if area != null else null
