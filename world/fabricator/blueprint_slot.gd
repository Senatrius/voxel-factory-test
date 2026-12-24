class_name BlueprintSlot
extends Interactable
## The ticket slot on the fabricator's console: with a ticket in the pocket and the console on,
## E feeds it in. The ticket slides in and is used up; its blueprint joins the list.
## The node sits at the slot's mouth, facing out along +Z.

const TICKET_SOURCE := preload("res://data/props/tickets/ticket_source.tres")
const TICKET_VOXEL := 0.01
const SLIDE_SECONDS := 0.7
## How far out the ticket starts (m).
const SLIDE_LENGTH := 0.16

static var _ticket_mesh: Mesh

@onready var _console := get_parent() as ScreenDevice


func _ready() -> void:
	Tickets.picked_up.connect(func(_blueprint: Blueprint) -> void: _update())
	Tickets.inserted.connect(func(_blueprint: Blueprint) -> void: _update())
	_console.powered_changed.connect(func(_powered: bool) -> void: _update())
	_update()


func _interact(_by: Node) -> void:
	if not _console.is_on():
		return
	if Tickets.insert_next() != null:
		_slide_in()


func get_prompt() -> String:
	if Tickets.get_carried().is_empty():
		return ""
	if not _console.is_on():
		return "The ticket reader has no power"
	return "Insert blueprint: %s" % Tickets.get_carried().front().display_name


func _update() -> void:
	enabled = not Tickets.get_carried().is_empty()


## Only for show: the blueprint is known already, so a save in between loses nothing.
func _slide_in() -> void:
	if _ticket_mesh == null:
		_ticket_mesh = VoxelPreview.build(TICKET_SOURCE.build_grid(), TICKET_SOURCE.get_palette())
	var size := _ticket_mesh.get_aabb().size * TICKET_VOXEL
	var ticket := MeshInstance3D.new()
	ticket.mesh = _ticket_mesh
	ticket.scale = Vector3.ONE * TICKET_VOXEL
	add_child(ticket)
	ticket.position = Vector3(-size.x * 0.5, 0.0, SLIDE_LENGTH - size.z * 0.5)
	var tween := ticket.create_tween()
	tween.tween_property(ticket, ^"position:z", -size.z, SLIDE_SECONDS).set_trans(Tween.TRANS_QUAD)
	tween.tween_callback(ticket.queue_free)
