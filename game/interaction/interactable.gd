class_name Interactable
extends Node3D
## Something the player can use with the interact action (E): a switch, a door, a generator.
## Put it anywhere under the physics body the player looks at; it registers itself on that body.
## When a body has several, the one closest to where the crosshair hits it is used.
##
## Connect to `interacted`, or extend this class and override _interact().

signal interacted(by: Node)

const _META := &"interactables"

## Text shown with the key, e.g. "Turn on".
@export var prompt := "Use"
@export var enabled := true
## Only used when the crosshair hits its body within this distance of it (meters); 0 = anywhere
## on the body. For a small control on a big body (a switch inside a cabinet), so looking at
## the rest of the body doesn't offer it.
@export var reach := 0.0

var _body: CollisionObject3D


## The interactable on `collider` closest to `point`, or null.
static func find(collider: Object, point: Vector3) -> Interactable:
	if collider == null or not collider.has_meta(_META):
		return null
	var best: Interactable = null
	var best_distance := INF
	for item: Interactable in collider.get_meta(_META):
		if not is_instance_valid(item) or not item.enabled:
			continue
		var distance := item.global_position.distance_squared_to(point)
		if item.reach > 0.0 and distance > item.reach * item.reach:
			continue
		if distance < best_distance:
			best = item
			best_distance = distance
	return best


func interact(by: Node) -> void:
	if not enabled:
		return
	_interact(by)
	interacted.emit(by)


## What the HUD shows for this, e.g. "Turn on". Override for text that changes.
func get_prompt() -> String:
	return prompt


func _interact(_by: Node) -> void:
	pass


func _enter_tree() -> void:
	_body = _find_body()
	if _body == null:
		push_warning("Interactable '%s' is not under a physics body." % name)
		return
	var list: Array = _body.get_meta(_META, [])
	list.append(self)
	_body.set_meta(_META, list)


func _exit_tree() -> void:
	if is_instance_valid(_body) and _body.has_meta(_META):
		var list: Array = _body.get_meta(_META)
		list.erase(self)
	_body = null


func _find_body() -> CollisionObject3D:
	var node := get_parent()
	while node != null:
		if node is CollisionObject3D:
			return node
		node = node.get_parent()
	return null
