extends Node
## Autoload "PowerGrid": works out which PowerDevices have power. Sources feed their sockets;
## power passes through devices that conduct (a closed switch, a lamp you can chain) and through
## wires whose voxels still connect end to end. A wire end plugs into the socket within
## SNAP_DISTANCE of it, so a device knocked away from its wire loses power.
##
## Recomputed when something changes (mark_dirty) and a few times per second anyway, since
## bodies move.

## How far a wire end may be from a socket and still be plugged in (meters).
const SNAP_DISTANCE := 0.1
## Seconds between refreshes when nothing reported a change.
const REFRESH_INTERVAL := 0.25

var _devices: Array[PowerDevice] = []
var _wires: Array[Wire] = []
var _dirty := true
var _timer := 0.0


func register_device(device: PowerDevice) -> void:
	_devices.append(device)
	mark_dirty()


func unregister_device(device: PowerDevice) -> void:
	_devices.erase(device)
	mark_dirty()


func register_wire(wire: Wire) -> void:
	_wires.append(wire)
	mark_dirty()


func unregister_wire(wire: Wire) -> void:
	_wires.erase(wire)
	mark_dirty()


func mark_dirty() -> void:
	_dirty = true


## The socket within SNAP_DISTANCE of a world point, or null.
func socket_at(point: Vector3) -> PowerSocket:
	var best: PowerSocket = null
	var best_distance := SNAP_DISTANCE * SNAP_DISTANCE
	for device in _devices:
		for socket in device.sockets:
			var distance := socket.global_position.distance_squared_to(point)
			if distance <= best_distance:
				best = socket
				best_distance = distance
	return best


func _physics_process(delta: float) -> void:
	_timer += delta
	if _dirty or _timer >= REFRESH_INTERVAL:
		refresh()


## Recomputes which devices are powered now.
func refresh() -> void:
	_dirty = false
	_timer = 0.0
	var links: Dictionary[PowerSocket, Array] = {}
	for device in _devices:
		if device.conducts() or device.is_source():
			for i in range(1, device.sockets.size()):
				_link(links, device.sockets[0], device.sockets[i])
	for wire in _wires:
		if not wire.conducts():
			continue
		var a := socket_at(wire.get_end(0))
		var b := socket_at(wire.get_end(1))
		if a != null and b != null:
			_link(links, a, b)

	var reached: Dictionary[PowerSocket, bool] = {}
	var queue: Array[PowerSocket] = []
	for device in _devices:
		if device.is_source():
			for socket in device.sockets:
				reached[socket] = true
				queue.append(socket)
	while not queue.is_empty():
		var socket: PowerSocket = queue.pop_back()
		for next: PowerSocket in links.get(socket, []):
			if not reached.has(next):
				reached[next] = true
				queue.append(next)

	for device in _devices:
		var fed := device.is_source()
		for socket in device.sockets:
			fed = fed or reached.has(socket)
		device.set_powered(fed and device.is_working())


static func _link(links: Dictionary[PowerSocket, Array], a: PowerSocket, b: PowerSocket) -> void:
	if not links.has(a):
		links[a] = []
	if not links.has(b):
		links[b] = []
	links[a].append(b)
	links[b].append(a)
