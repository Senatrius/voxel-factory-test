class_name PowerSocket
extends Marker3D
## A point on a PowerDevice where a Wire end plugs in. Place it under the device's scene; wires
## connect to any socket within PowerGrid.SNAP_DISTANCE of their end.

## The device this socket belongs to (the nearest PowerDevice above it).
var device: PowerDevice


func _enter_tree() -> void:
	var node := get_parent()
	while node != null and not node is PowerDevice:
		node = node.get_parent()
	device = node as PowerDevice
