class_name WireScanMode
extends ScannerMode
## Scanner mode: every cable, buried ones too, as a faint glowing line seen through walls and
## floors. Live cables are blue with pulses running the way power flows; dead ones (cut,
## unplugged, switched off upstream) are grey and still. Device sockets show as small markers,
## lit when the device has power.

const LINE_SHADER := preload("res://player/tools/scanner/scan_line.gdshader")

## Thickness of the drawn lines (meters).
@export var thickness := 0.02
## Size of the socket markers (meters).
@export var socket_size := 0.05

var _material := ShaderMaterial.new()
## Sockets: the same look, lit when powered but without pulses.
var _socket_material := ShaderMaterial.new()
var _lines: Dictionary[Wire, MeshInstance3D] = {}
var _sockets: Dictionary[PowerSocket, MeshInstance3D] = {}
var _socket_mesh := BoxMesh.new()


func _ready() -> void:
	_material.shader = LINE_SHADER
	_socket_material.shader = LINE_SHADER
	_socket_material.set_shader_parameter(&"pulse_glow", 0.0)
	_socket_material.set_shader_parameter(&"live_glow", 0.9)
	_socket_mesh.size = Vector3.ONE * socket_size
	_socket_mesh.material = _socket_material


func _on_enter() -> void:
	_rebuild()
	PowerGrid.refreshed.connect(_on_grid_refreshed)


func _on_exit() -> void:
	if PowerGrid.refreshed.is_connected(_on_grid_refreshed):
		PowerGrid.refreshed.disconnect(_on_grid_refreshed)
	for node in _lines.values() + _sockets.values():
		node.queue_free()
	_lines.clear()
	_sockets.clear()


## The line drawn for a wire while showing (for tests), or null.
func get_line(wire: Wire) -> MeshInstance3D:
	return _lines.get(wire)


func _on_grid_refreshed() -> void:
	var wires := PowerGrid.get_wires()
	if wires.size() != _lines.size() or wires.any(func(wire: Wire) -> bool: return not _lines.has(wire)):
		_rebuild()
		return
	_update_state()


func _rebuild() -> void:
	for node in _lines.values() + _sockets.values():
		node.queue_free()
	_lines.clear()
	_sockets.clear()
	for wire in PowerGrid.get_wires():
		var line := MeshInstance3D.new()
		line.mesh = _line_mesh(wire.get_route())
		line.material_override = _material
		line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(line)
		_lines[wire] = line
	for device in PowerGrid.get_devices():
		for socket in device.sockets:
			var marker := MeshInstance3D.new()
			marker.mesh = _socket_mesh
			marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(marker)
			marker.global_position = socket.global_position
			_sockets[socket] = marker
	_update_state()


func _update_state() -> void:
	for wire in _lines:
		_lines[wire].set_instance_shader_parameter(&"flow", float(PowerGrid.get_wire_flow(wire)))
	for socket in _sockets:
		var marker := _sockets[socket]
		if not is_instance_valid(socket):
			continue
		marker.global_position = socket.global_position
		var device := socket.get_parent() as PowerDevice
		marker.set_instance_shader_parameter(&"flow", 1.0 if device != null and device.powered else 0.0)


## Boxes along each straight stretch of the route, overlapping at the corners; UV.x is the
## distance along the cable from its first end.
func _line_mesh(points: PackedVector3Array) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var distance := 0.0
	var half := thickness * 0.5
	for i in range(1, points.size()):
		var a := points[i - 1]
		var b := points[i]
		var length := a.distance_to(b)
		if length <= 0.0:
			continue
		var direction := (b - a) / length
		var low := a.min(b) - Vector3.ONE * half
		var high := a.max(b) + Vector3.ONE * half
		for face in _box_faces(low, high):
			for corner in face:
				# Distance along the cable at this corner.
				var t := clampf((corner - a).dot(direction), -half, length + half)
				tool.set_uv(Vector2(distance + t, 0.0))
				tool.add_vertex(corner)
		distance += length
	return tool.commit()


## The 12 triangles of a box, as 6 faces of 6 corners each.
static func _box_faces(low: Vector3, high: Vector3) -> Array[PackedVector3Array]:
	var c := [
		Vector3(low.x, low.y, low.z), Vector3(high.x, low.y, low.z), Vector3(high.x, high.y, low.z), Vector3(low.x, high.y, low.z),
		Vector3(low.x, low.y, high.z), Vector3(high.x, low.y, high.z), Vector3(high.x, high.y, high.z), Vector3(low.x, high.y, high.z),
	]
	var quads := [[0, 1, 2, 3], [5, 4, 7, 6], [4, 0, 3, 7], [1, 5, 6, 2], [3, 2, 6, 7], [4, 5, 1, 0]]
	var faces: Array[PackedVector3Array] = []
	for q in quads:
		faces.append(PackedVector3Array([c[q[0]], c[q[1]], c[q[2]], c[q[0]], c[q[2]], c[q[3]]]))
	return faces
