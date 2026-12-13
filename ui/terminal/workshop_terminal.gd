class_name WorkshopTerminal
extends PanelContainer
## Content of the workshop terminal's screen: money, totals and every upgrade for sale, as a
## service manual of schematics (UpgradeManual).

@onready var _stats: Label = %Stats
@onready var upgrades: UpgradeManual = %Upgrades


func _ready() -> void:
	Wallet.changed.connect(func(_money: float) -> void: _refresh())
	Upgrades.changed.connect(func(_id: StringName) -> void: _refresh())
	_refresh()


func _refresh() -> void:
	var owned := 0
	var total := 0
	for def in Upgrades.catalog.upgrades:
		owned += Upgrades.get_level(def.id)
		total += def.max_level
	_stats.text = "Earned so far %s   ·   Upgrades %d / %d" % [Wallet.format(Wallet.total_earned), owned, total]
