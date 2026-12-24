class_name PartsBin
extends Node3D
## An open bin for salvaged parts and found items. Loose things dropped in stay there until
## they are sold (sell(), sell_all(), from the bin's terminal), so you can take something back
## out. It buys parts that were cut free and found things, for less if they are damaged. Plain
## scrap pays nothing and stays in the bin: that is for the crucible.

signal sold(label: String, amount: float)
## The set of things in the bin changed (something dropped in, taken out, sold).
signal contents_changed

const GROUP := &"parts_bin"
## Height above the bin where the floating "+$" appears.
const PAYOUT_TEXT_HEIGHT := 1.1

@export var sell_zone: Area3D

var _items: Array[VoxelBody] = []


func _ready() -> void:
	add_to_group(GROUP)


# Polls the zone rather than trusting enter/exit signals: a body whose collision is rebuilt (cut
# while in the bin) can briefly be reported as gone.
func _physics_process(_delta: float) -> void:
	var now: Array[VoxelBody] = []
	for node in sell_zone.get_overlapping_bodies():
		var body := node as VoxelBody
		if body != null and not body.freeze and not body.is_queued_for_deletion():
			now.append(body)
	var changed := now.size() != _items.size()
	if not changed:
		for body in now:
			if not _items.has(body):
				changed = true
				break
	if not changed:
		return
	# Keep the order things went in.
	var kept: Array[VoxelBody] = []
	for body in _items:
		if now.has(body):
			kept.append(body)
	for body in now:
		if not kept.has(body):
			kept.append(body)
	_items = kept
	contents_changed.emit()


## Loose things in the bin, in the order they went in.
func get_items() -> Array[VoxelBody]:
	_prune()
	return _items.duplicate()


## What an item would pay now (after upgrades).
static func price_of(body: VoxelBody) -> float:
	return Wallet.sale_price(Appraisal.salvage_value(body))


## What everything in the bin would pay now.
func get_total() -> float:
	var total := 0.0
	for body in get_items():
		total += price_of(body)
	return total


## Sells one item in the bin. Returns what it paid (0 if it isn't in the bin).
func sell(body: VoxelBody) -> float:
	_prune()
	if not _items.has(body) or Appraisal.salvage_value(body) <= 0.0:
		return 0.0
	_items.erase(body)
	var amount := Wallet.earn(Appraisal.salvage_value(body), global_position + Vector3.UP * PAYOUT_TEXT_HEIGHT)
	sold.emit(Appraisal.label(body), amount)
	body.queue_free()
	contents_changed.emit()
	return amount


## Sells everything it buys as one payment; plain scrap stays. Returns what it paid.
func sell_all() -> float:
	var base := 0.0
	var items := get_items().filter(func(body: VoxelBody) -> bool: return Appraisal.salvage_value(body) > 0.0)
	if items.is_empty():
		return 0.0
	for body in items:
		base += Appraisal.salvage_value(body)
		_items.erase(body)
		body.queue_free()
	var amount := Wallet.earn(base, global_position + Vector3.UP * PAYOUT_TEXT_HEIGHT)
	sold.emit("%d items" % items.size(), amount)
	contents_changed.emit()
	return amount


## Drops things that are gone or were frozen in place meanwhile.
func _prune() -> void:
	for i in range(_items.size() - 1, -1, -1):
		var body := _items[i]
		if not is_instance_valid(body) or body.is_queued_for_deletion() or body.freeze:
			_items.remove_at(i)
