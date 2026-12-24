class_name PowerDevice
extends Node3D
## Base of everything on the power network: sources, switches, lamps. Attach a device scene to a
## prop with AttachSceneFeature (it becomes a child of the prop's VoxelBody) and give it
## PowerSocket children where wires plug in.
##
## A device works only while its body holds enough of required_part (a lamp needs its bulb), so
## cutting the important bit off breaks it. Sockets of one device are joined inside it while
## conducts() is true; PowerGrid works out what is powered and calls _set_powered().

signal powered_changed(powered: bool)

## The part that must stay intact for the device to work. None: always works.
@export var required_part: VoxelPart
@export_range(0.0, 1.0) var min_integrity := 0.6

var powered := false
var body: VoxelBody
var sockets: Array[PowerSocket] = []


func _enter_tree() -> void:
	PowerGrid.register_device(self)


func _exit_tree() -> void:
	PowerGrid.unregister_device(self)


func _ready() -> void:
	body = _find_body()
	for node in find_children("*", "PowerSocket", true, false):
		sockets.append(node as PowerSocket)
	update_body_lights()


## True while its body exists and still has its required part.
func is_working() -> bool:
	if body == null or not is_instance_valid(body) or body.is_queued_for_deletion():
		return false
	if required_part == null or body.tags == null:
		return true
	return body.get_part_integrity(body.tags.parts.find(required_part)) >= min_integrity


## Whether power passes between this device's sockets (a closed switch, a lamp you can chain).
func conducts() -> bool:
	return is_working()


## Whether this device feeds power into the network.
func is_source() -> bool:
	return false


## Called by PowerGrid when the device gains or loses power.
func set_powered(value: bool) -> void:
	if value == powered:
		return
	powered = value
	_on_powered_changed(value)
	update_body_lights()
	powered_changed.emit(value)


## Whether the lights painted on its body (the palette's glow slots) are on. Override when that
## takes more than power.
func is_lit() -> bool:
	return powered and is_working()


## Switches the body's painted lights to is_lit(). Call when what is_lit() depends on changes.
func update_body_lights() -> void:
	if body != null and is_instance_valid(body):
		body.set_lit(is_lit())


## Override to react (light on, motor spinning).
func _on_powered_changed(_value: bool) -> void:
	pass


func _find_body() -> VoxelBody:
	var node := get_parent()
	while node != null and not node is VoxelBody:
		node = node.get_parent()
	return node as VoxelBody
