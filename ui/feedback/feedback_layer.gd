class_name FeedbackLayer
extends Node3D
## World-space payoff feedback: floating money text where money is made, and the moment a
## piece is cut loose, what its part sells for or how much slag is in it. Listens to Wallet and to every VoxelBody in the tree.

## A salvage part came off in one piece.
signal part_freed(world_position: Vector3)

@export var earned_color := Color(0.55, 1.0, 0.45)
@export var part_color := Color(0.55, 0.9, 1.0)
@export var slag_color := Color(1.0, 0.62, 0.25)
@export var rise := 0.45
@export var duration := 1.3


func _ready() -> void:
	Wallet.earned.connect(_on_earned)
	get_tree().node_added.connect(_on_node_added)
	for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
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
	var part_value := Wallet.sale_price(Appraisal.salvage_value(piece))
	if part_value > 0.0:
		# Freed a component in one piece: celebrate it, it's the bigger payday.
		show_text(center + Vector3.UP * 0.15, "%s  %s" % [Appraisal.label(piece), Wallet.format(part_value)],
				part_color, 1.4)
		part_freed.emit(center)
		return
	var slag := Appraisal.slag_in(piece)
	if slag < 0.1:
		return
	var size := clampf(0.9 + log(1.0 + slag) * 0.12, 0.9, 1.6)
	show_text(center + Vector3.UP * 0.1, "%.1f slag" % slag, slag_color, size)


func _on_earned(amount: float, world_position: Vector3) -> void:
	if not world_position.is_finite():
		return
	show_text(world_position, "+" + Wallet.format(amount), earned_color, 1.1)
