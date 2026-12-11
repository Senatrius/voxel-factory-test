class_name FeedbackLayer
extends Node3D
## World-space payoff feedback: floating money text where money is made, and the value of a
## piece the moment it is cut loose. Listens to Wallet and to every VoxelBody in the tree.

@export var earned_color := Color(0.55, 1.0, 0.45)
@export var part_color := Color(0.55, 0.9, 1.0)
@export var value_color := Color(1.0, 0.85, 0.35)
@export var rise := 0.45
@export var duration := 1.3


func _ready() -> void:
	Wallet.earned.connect(_on_earned)
	get_tree().node_added.connect(_on_node_added)
	for node in get_tree().get_nodes_in_group(&"voxel_bodies"):
		_on_node_added(node)


func show_text(world_position: Vector3, text: String, color: Color, size := 1.0) -> void:
	var label := Label3D.new()
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.fixed_size = true
	label.pixel_size = 0.0012 * size
	label.font_size = 42
	label.outline_size = 14
	label.modulate = color
	label.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
	label.top_level = true
	add_child(label)
	label.global_position = world_position
	var tween := label.create_tween().set_parallel()
	tween.tween_property(label, "global_position", world_position + Vector3.UP * rise, duration) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(label, "modulate:a", 0.0, duration * 0.4).set_delay(duration * 0.6)
	tween.chain().tween_callback(label.queue_free)
	# A quick pop in size reads as "you got something".
	label.scale = Vector3.ONE * 0.6
	tween.tween_property(label, "scale", Vector3.ONE, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _on_node_added(node: Node) -> void:
	var body := node as VoxelBody
	if body != null and not body.piece_detached.is_connected(_on_piece_detached):
		body.piece_detached.connect(_on_piece_detached)


func _on_piece_detached(piece: VoxelBody) -> void:
	var center := piece.global_transform * piece.center_of_mass
	var part_value: float = piece.get_part_value() * Upgrades.get_value(&"scrap_price", 1.0)
	if part_value > 0.0:
		# Freed a component in one piece: celebrate it, it's the bigger payday.
		show_text(center + Vector3.UP * 0.15, "%s  %s" % [PartsBin.describe(piece), Wallet.format(part_value)],
				part_color, 1.4)
		return
	var value := piece.get_value() * Upgrades.get_value(&"scrap_price", 1.0)
	if value < 0.01:
		return
	var size := clampf(0.9 + log(1.0 + value) * 0.12, 0.9, 1.8)
	show_text(center + Vector3.UP * 0.1, Wallet.format(value), value_color, size)


func _on_earned(amount: float, world_position: Vector3) -> void:
	if not world_position.is_finite():
		return
	show_text(world_position, "+" + Wallet.format(amount), earned_color, 1.1)
