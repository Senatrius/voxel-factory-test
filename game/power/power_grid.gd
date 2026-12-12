extends Node
## Autoload "PowerGrid": works out which PowerDevices have power. Sources feed their sockets;
## power passes through devices that conduct (a closed switch, a lamp you can chain) and through
## wires whose voxels still connect end to end. A wire end plugs into the socket within
## SNAP_DISTANCE of it, so a device knocked away from its wire loses power.
##
## Recomputed when something changes (mark_dirty) and a few times per second anyway, since
## bodies move. Also knows which way power flows in each wire (get_wire_flow), for the scanner.

## After each recompute.
signal refreshed

## How far a wire end may be from a socket and still be plugged in (meters).
const SNAP_DISTANCE := 0.1
## Seconds between refreshes when nothing reported a change.
const REFRESH_INTERVAL := 0.25

var _devices: Array[PowerDevice] = []
## Per wire: 1 when power flows from its end 0 to its end 1, -1 the other way, 0 no power.
var _flows: Dictionary[Wire, int] = {}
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
	_flows.erase(wire)
	_wires.erase(wire)
	mark_dirty()


func mark_dirty() -> void:
	_dirty = true


## The socket within SNAP_DISTANCE of a world point, or null.
func get_wires() -> Array[Wire]:
	return _wires.duplicate()


func get_devices() -> Array[PowerDevice]:
	return _devices.duplicate()


## 1 when power flows from the wire's end 0 to its end 1, -1 the other way, 0 when it carries
## none (cut, unplugged, or nothing upstream is feeding it).
func get_wire_flow(wire: Wire) -> int:
	return _flows.get(wire, 0)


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

	# Breadth first from the sources, so each socket knows how many links it is from one: power
	# in a wire flows from its nearer end to its further one.
	var hops: Dictionary[PowerSocket, int] = {}
	var queue: Array[PowerSocket] = []
	for device in _devices:
		if device.is_source():
			for socket in device.sockets:
				hops[socket] = 0
				queue.append(socket)
	var head := 0
	while head < queue.size():
		var socket := queue[head]
		head += 1
		for next: PowerSocket in links.get(socket, []):
			if not hops.has(next):
				hops[next] = hops[socket] + 1
				queue.append(next)

	_flows.clear()
	for wire in _wires:
		var a := socket_at(wire.get_end(0))
		var b := socket_at(wire.get_end(1))
		var flow := 0
		if wire.conducts() and a != null and b != null and hops.has(a) and hops.has(b):
			flow = 1 if hops[a] <= hops[b] else -1
		_flows[wire] = flow

	for device in _devices:
		var fed := device.is_source()
		for socket in device.sockets:
			fed = fed or hops.has(socket)
		device.set_powered(fed and device.is_working())
	refreshed.emit()


static func _link(links: Dictionary[PowerSocket, Array], a: PowerSocket, b: PowerSocket) -> void:
	if not links.has(a):
		links[a] = []
	if not links.has(b):
		links[b] = []
	links[a].append(b)
	links[b].append(a)
