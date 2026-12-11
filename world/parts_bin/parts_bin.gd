class_name PartsBin
extends Node3D
## An open bin for salvaged parts and found items. Anything loose dropped in is sold on the
## spot for Appraisal.bin_value(): freed parts at their price (less for damage), everything else
## at a fraction of its melt value, so the crucible stays the place for plain scrap.

signal sold(label: String, amount: float)

## Height above the bin where the floating "+$" appears.
const PAYOUT_TEXT_HEIGHT := 1.1

@export var sell_zone: Area3D


func _ready() -> void:
	sell_zone.body_entered.connect(_on_body_entered)


func _on_body_entered(node: Node3D) -> void:
	var body := node as VoxelBody
	if body == null or body.freeze or body.is_queued_for_deletion():
		return
	var amount := Wallet.earn(Appraisal.bin_value(body), global_position + Vector3.UP * PAYOUT_TEXT_HEIGHT)
	sold.emit(Appraisal.label(body), amount)
	body.queue_free()
