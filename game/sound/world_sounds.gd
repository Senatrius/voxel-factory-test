class_name WorldSounds
extends Node
## The sounds of a level that belong to no scene of their own: payoffs (money, slag, tickets,
## upgrades), doors, and scrap being cut loose and knocked about. Listens; nothing calls it.

@export var feedback: FeedbackLayer
@export var impacts: ImpactSounds
## Seconds of silence while the level sets itself up (Sounds.hush).
@export var settle_time := 1.5

@export_group("Payoffs")
@export var cash: SoundCue
@export var slag: SoundCue
@export var upgrade: SoundCue
@export var ticket_found: SoundCue
@export var ticket_inserted: SoundCue
@export var part_freed: SoundCue

@export_group("Things")
@export var piece_cut: SoundCue
@export var door_open: SoundCue
@export var door_shut: SoundCue

@export_group("Player")
@export var switch: SoundCue

## Pieces with fewer voxels than this come off silently.
const MIN_PIECE_VOXELS := 12


func _ready() -> void:
	Sounds.hush(settle_time)
	Wallet.earned.connect(func(_amount: float, at: Vector3) -> void: _play(cash, at))
	Slag.collected.connect(func(_units: float, at: Vector3) -> void: _play(slag, at))
	Upgrades.bought.connect(func(_id: StringName) -> void: Sounds.play(upgrade))
	Tickets.picked_up.connect(func(_blueprint: Blueprint) -> void: Sounds.play(ticket_found))
	Tickets.inserted.connect(func(_blueprint: Blueprint) -> void: Sounds.play(ticket_inserted))
	if feedback != null:
		feedback.part_freed.connect(func(at: Vector3) -> void: _play(part_freed, at))
	get_tree().node_added.connect(_watch)
	for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
		_watch(node)
		for child in node.get_children():
			_watch(child)
	_watch_player.call_deferred()


func _watch(node: Node) -> void:
	if node is VoxelBody:
		if not node.piece_detached.is_connected(_on_piece_detached):
			node.piece_detached.connect(_on_piece_detached)
	elif node is HingedDoor:
		if not node.swung.is_connected(_on_door_swung):
			node.swung.connect(_on_door_swung.bind(node))
			node.latched.connect(_on_door_latched.bind(node))
	elif node is SlidingPanel:
		if not node.released.is_connected(_on_panel_released):
			node.released.connect(_on_panel_released)


func _watch_player() -> void:
	var player := get_tree().get_first_node_in_group(Player.GROUP) as Player
	if player == null:
		return
	player.flashlight.toggled.connect(func(_on: bool) -> void: Sounds.play(switch))
	player.torch.tip_changed.connect(func(_tip: TorchTip) -> void: Sounds.play(switch))
	player.torch.strip_turned.connect(func(_vertical: bool) -> void: Sounds.play(switch))
	player.grab.grabbed.connect(impacts.ignore)
	player.grab.released.connect(impacts.watch)


## Payoffs come from a spot in the world, or from nowhere in particular.
func _play(cue: SoundCue, at: Vector3) -> void:
	if at.is_finite():
		Sounds.play_at(cue, at)
	else:
		Sounds.play(cue)


func _on_piece_detached(piece: VoxelBody) -> void:
	if piece.solid_count < MIN_PIECE_VOXELS:
		return
	impacts.watch(piece)
	Sounds.play_at(piece_cut, piece.global_transform * piece.center_of_mass,
			ImpactSounds.loudness_of(piece.mass), ImpactSounds.pitch_of(piece.mass))


func _on_panel_released(panel: VoxelBody) -> void:
	impacts.watch(panel)
	Sounds.play_at(piece_cut, panel.global_position, ImpactSounds.loudness_of(panel.mass), ImpactSounds.pitch_of(panel.mass))


func _on_door_swung(_opening: bool, door: HingedDoor) -> void:
	Sounds.play_at(door_open, door.global_position)


func _on_door_latched(door: HingedDoor) -> void:
	Sounds.play_at(door_shut, door.global_position)
