class_name ThrowTool
extends Node3D
## Throws charges from the player's pockets where the camera looks (G), and picks which kind (X).
## Sits under the camera.

signal changed

@export var kinds: Array[ThrowableDef] = []
## Whoever throws: what is thrown passes through them at first, and shares their speed.
@export var thrower: CharacterBody3D

const COOLDOWN := 0.45
## Where it leaves the hand, from the camera (m).
const HAND := Vector3(0.22, -0.12, -0.55)
## Seconds it can't hit the thrower.
const PASS_TIME := 0.5
const SPIN := 6.0

## Hands are busy (a ladder).
var holstered := false
var selected := 0

var _counts: Dictionary[ThrowableDef, int] = {}
var _cooldown := 0.0


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	_cooldown -= delta
	if _cooldown <= 0.0:
		set_process(false)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(InputActions.THROW):
		throw_selected()
	elif event.is_action_pressed(InputActions.NEXT_THROWABLE):
		select_next()


func get_selected() -> ThrowableDef:
	return kinds[selected] if selected < kinds.size() else null


func get_count(kind: ThrowableDef) -> int:
	return _counts.get(kind, 0)


func is_empty() -> bool:
	return kinds.all(func(kind: ThrowableDef) -> bool: return get_count(kind) == 0)


## Puts up to `count` in the pockets; returns how many fitted.
func give(kind: ThrowableDef, count: int) -> int:
	var fits := clampi(kind.most_carried - get_count(kind), 0, count)
	if fits > 0:
		_counts[kind] = get_count(kind) + fits
		if get_count(get_selected()) == 0:
			selected = kinds.find(kind)
		changed.emit()
	return fits


## The next kind there is any of.
func select_next() -> void:
	for i in range(1, kinds.size() + 1):
		var next := (selected + i) % kinds.size()
		if get_count(kinds[next]) > 0:
			selected = next
			changed.emit()
			return


## Throws one of the selected kind. Returns it, or null when there is none or hands are busy.
func throw_selected() -> VoxelBody:
	var kind := get_selected()
	if kind == null or get_count(kind) == 0 or holstered or _cooldown > 0.0:
		return null
	_counts[kind] -= 1
	_cooldown = COOLDOWN
	set_process(true)
	var body := _throw(kind)
	if get_count(kind) == 0:
		select_next()
	changed.emit()
	return body


func save_state() -> Dictionary:
	var counts := {}
	for kind in _counts:
		counts[kind.resource_path] = _counts[kind]
	return {"counts": counts, "selected": selected}


func load_state(state: Dictionary) -> void:
	_counts.clear()
	var counts: Dictionary = state.get("counts", {})
	for kind in kinds:
		_counts[kind] = clampi(counts.get(kind.resource_path, 0), 0, kind.most_carried)
	selected = clampi(state.get("selected", 0), 0, maxi(kinds.size() - 1, 0))
	changed.emit()


func _throw(kind: ThrowableDef) -> VoxelBody:
	var hand := to_global(HAND)
	# Not through a wall the player stands against.
	var ray := PhysicsRayQueryParameters3D.create(global_position, hand, PhysicsLayers.WORLD, [thrower.get_rid()])
	if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
		hand = global_position
	var body := kind.preset.spawn(thrower.get_parent(), Transform3D(global_basis.orthonormalized(), hand), VoxelBodyPreset.Pivot.CENTER)
	var forward := -global_basis.z
	body.linear_velocity = (forward + Vector3.UP * kind.throw_lift).normalized() * kind.throw_speed + thrower.velocity
	body.angular_velocity = global_basis.x * -SPIN
	body.add_collision_exception_with(thrower)
	var id := body.get_instance_id()
	get_tree().create_timer(PASS_TIME, false, true).timeout.connect(func() -> void:
		var thrown := instance_from_id(id) as VoxelBody
		if thrown != null:
			thrown.remove_collision_exception_with(thrower))
	var charge := Hazard.find_on(body) as FusedCharge
	if charge != null:
		charge.arm()
	Sounds.play_at(kind.throw_sound, hand)
	return body
