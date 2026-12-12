class_name ComponentScanMode
extends ScannerMode
## Scanner mode: salvageable parts inside things nearby, seen through whatever is in front, as
## boxes around each part's voxels: green when intact, shading to red as it is damaged, grey
## once it is worth nothing. Parts of the thing under the crosshair, and anything close, get a
## label with condition and price. Finds in closed lockers and chests show up too.

const BOX_SHADER := preload("res://player/tools/scanner/scan_box.gdshader")

@export var scan_range := 8.0
## Labels within this distance (and on the thing under the crosshair).
@export var label_range := 2.5
## Seconds between looks for what is in range (boxes follow moving things every frame).
@export var refresh_interval := 0.25
@export var good_color := Color(0.35, 1.0, 0.5)
@export var bad_color := Color(1.0, 0.35, 0.2)
@export var worthless_color := Color(0.45, 0.47, 0.52)

## Per shown part: the body, its slot, and its box (edges and fill) and label.
var _shown: Array[Marker] = []
var _timer := 0.0
var _edge_mesh: ArrayMesh
var _fill_mesh := BoxMesh.new()
var _edge_material := ShaderMaterial.new()
var _fill_material := ShaderMaterial.new()


func _ready() -> void:
	_edge_material.shader = BOX_SHADER
	_fill_material.shader = BOX_SHADER
	_fill_material.set_shader_parameter(&"strength", 0.07)
	_fill_mesh.size = Vector3.ONE
	_edge_mesh = _unit_edges()


func _on_enter() -> void:
	_timer = 0.0


func _on_exit() -> void:
	for marker in _shown:
		marker.free_nodes()
	_shown.clear()


## What is shown now (for tests): one entry per part, [body, slot, label text].
func get_shown() -> Array:
	var out := []
	for marker in _shown:
		out.append([marker.body, marker.slot, marker.label.text if marker.label.visible else ""])
	return out


func _process(delta: float) -> void:
	if not is_showing():
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = refresh_interval
		_refresh()
	_place()


func _refresh() -> void:
	var found := {}
	for body in _bodies_in_range():
		var bounds := body.get_part_bounds()
		for slot in bounds:
			if body.tags.parts[slot] is ScrapPart:
				found[[body, slot]] = true
	for i in range(_shown.size() - 1, -1, -1):
		var marker := _shown[i]
		if not is_instance_valid(marker.body) or not found.has([marker.body, marker.slot]):
			marker.free_nodes()
			_shown.remove_at(i)
		else:
			found.erase([marker.body, marker.slot])
	for key in found:
		_shown.append(_make_marker(key[0], key[1]))


func _place() -> void:
	var camera := get_viewport().get_camera_3d()
	var looked_at: VoxelBody = null
	var player := get_tree().get_first_node_in_group(Player.GROUP) as Player
	if player != null:
		looked_at = player.grab.looked_at
	for marker in _shown:
		if not is_instance_valid(marker.body):
			continue
		var bounds: Dictionary[int, AABB] = marker.body.get_part_bounds()
		if not bounds.has(marker.slot):
			marker.box.visible = false
			marker.label.visible = false
			continue
		var box := bounds[marker.slot]
		var basis := marker.body.global_basis * Basis.from_scale(box.size)
		var center := marker.body.global_transform * box.get_center()
		marker.box.global_transform = Transform3D(basis, center)
		marker.box.visible = true
		var condition := Appraisal.PartCondition.new(marker.body.tags.parts[marker.slot], marker.body.get_part_integrity(marker.slot))
		var tint := worthless_color if not condition.is_intact_enough() else bad_color.lerp(good_color, condition.integrity)
		marker.box.set_instance_shader_parameter(&"tint", Vector3(tint.r, tint.g, tint.b))
		marker.fill.set_instance_shader_parameter(&"tint", Vector3(tint.r, tint.g, tint.b))
		var near := camera != null and camera.global_position.distance_to(center) <= label_range
		marker.label.visible = near or marker.body == looked_at
		if marker.label.visible:
			marker.label.global_position = center + Vector3.UP * (box.size.y * 0.5 + 0.06)
			marker.label.modulate = tint
			marker.label.text = "%s  ·  %s" % [condition.describe(), Wallet.format(Wallet.sale_price(condition.price()))]


## Tagged bodies within scan_range. (Walks the body group rather than asking physics: a shape
## query reports one hit per collision shape, and voxel bodies have many, so a few big ones would
## use up any result limit.)
func _bodies_in_range() -> Array[VoxelBody]:
	var out: Array[VoxelBody] = []
	var origin := scanner.global_position
	var reach := scan_range * scan_range
	for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
		var body := node as VoxelBody
		if body == null or body.tags == null or body.is_queued_for_deletion():
			continue
		var center := body.global_transform * (body.get_extent() * 0.5)
		if center.distance_squared_to(origin) <= reach:
			out.append(body)
	return out


func _make_marker(body: VoxelBody, slot: int) -> Marker:
	var marker := Marker.new()
	marker.body = body
	marker.slot = slot
	marker.box = MeshInstance3D.new()
	marker.box.mesh = _edge_mesh
	marker.box.material_override = _edge_material
	marker.box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(marker.box)
	marker.fill = MeshInstance3D.new()
	marker.fill.mesh = _fill_mesh
	marker.fill.material_override = _fill_material
	marker.fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.box.add_child(marker.fill)
	marker.label = Label3D.new()
	marker.label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.label.no_depth_test = true
	marker.label.fixed_size = true
	marker.label.pixel_size = 0.0015
	marker.label.font_size = 28
	marker.label.outline_size = 8
	marker.label.render_priority = 10
	marker.label.outline_render_priority = 9
	marker.label.visible = false
	add_child(marker.label)
	return marker


## The 12 edges of a unit box centred on the origin, as lines.
static func _unit_edges() -> ArrayMesh:
	var lines := ArrayMesh.new()
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_LINES)
	var c := []
	for i in 8:
		c.append(Vector3(0.5 if i & 1 else -0.5, 0.5 if i & 2 else -0.5, 0.5 if i & 4 else -0.5))
	for edge in [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]:
		tool.add_vertex(c[edge[0]])
		tool.add_vertex(c[edge[1]])
	tool.commit(lines)
	return lines


class Marker:
	var body: VoxelBody
	var slot: int
	var box: MeshInstance3D
	var fill: MeshInstance3D
	var label: Label3D

	func free_nodes() -> void:
		for node in [box, label]:
			if is_instance_valid(node):
				node.queue_free()
