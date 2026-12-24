class_name TicketCollectible
extends Collectible
## Made by TicketFeature: interacting pockets the ticket. A ticket can't be lost: one that ends
## up in a crucible or falls out of the world goes to the player's pocket by itself.

const CHECK_INTERVAL := 0.5
const LOST_HEIGHT := -5.0

var blueprint: Blueprint

var _timer := 0.0


func get_prompt() -> String:
	return "Take blueprint: %s" % blueprint.display_name


func _interact(_by: Node) -> void:
	_pocket()


func _physics_process(delta: float) -> void:
	_timer += delta
	if _timer < CHECK_INTERVAL:
		return
	_timer = 0.0
	var body := get_parent() as VoxelBody
	if body.global_position.y < LOST_HEIGHT:
		_pocket()
		return
	for crucible: Crucible in get_tree().get_nodes_in_group(Crucible.GROUP):
		if crucible.melt_zone.overlaps_body(body):
			_pocket()
			return


func _pocket() -> void:
	var body := get_parent() as VoxelBody
	if body.is_queued_for_deletion():
		return
	Tickets.pick_up(blueprint)
	body.queue_free()
