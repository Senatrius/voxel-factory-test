class_name Collectible
extends Interactable
## Made by CollectibleFeature: interacting pays the body's salvage value and removes the body.

var verb := "Take"


func get_prompt() -> String:
	var body := get_parent() as VoxelBody
	return "%s %s" % [verb, Wallet.format(Wallet.sale_price(Appraisal.salvage_value(body)))]


func _interact(_by: Node) -> void:
	var body := get_parent() as VoxelBody
	if body == null or body.is_queued_for_deletion():
		return
	Wallet.earn(Appraisal.salvage_value(body), body.global_position)
	body.wake_neighbours()
	body.queue_free()
