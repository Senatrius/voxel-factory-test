class_name PartsBin
extends Node3D
## An open bin for salvaged parts and found items. Anything loose dropped in is sold on the
## spot: intact parts at their price (less for damage), everything else at a fraction of its
## melt value, so the crucible stays the place for plain scrap.

signal sold(body_name: String, amount: float)

@export var sell_zone: Area3D


func _ready() -> void:
	sell_zone.body_entered.connect(_on_body_entered)


func _on_body_entered(node: Node3D) -> void:
	var body := node as VoxelBody
	if body == null or body.freeze or body.is_queued_for_deletion():
		return
	var amount := body.get_sale_value()
	var label := describe(body)
	Wallet.earn(amount, global_position + Vector3.UP * 1.1)
	sold.emit(label, amount)
	body.queue_free()


## "Compressor (92%)" for a piece that is mostly one part, otherwise the body's name.
static func describe(body: VoxelBody) -> String:
	var best: VoxelPart = null
	var best_integrity := 0.0
	for entry in body.get_parts():
		var part: VoxelPart = entry[0]
		if part.value_at(entry[1]) > 0.0 and (best == null or part.value > best.value):
			best = part
			best_integrity = entry[1]
	if best == null:
		return body.display_name
	return "%s (%d%%)" % [best.display_name, roundi(best_integrity * 100.0)]
