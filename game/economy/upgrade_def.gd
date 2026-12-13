@tool
class_name UpgradeDef
extends Resource
## One purchasable upgrade. Systems read its effect with Upgrades.get_value(id, base).

enum Mode {
	## value = base * per_level ^ level
	MULTIPLY,
	## value = base + per_level * level
	ADD,
}

@export var id: StringName
@export var display_name := ""
@export_multiline var description := ""
@export var base_cost := 10.0
## Each level costs this much more than the previous one.
@export var cost_growth := 1.6
@export var mode := Mode.MULTIPLY
@export var per_level := 1.25
@export var max_level := 10
@export_group("Shown as")
## What the upgrade changes, in the game's own terms, for the terminal: "Lifts", "Reach".
@export var stat_label := ""
## The value at level 0 in those terms (it changes as the upgrade's own value does), its unit
## and how many decimals to show: 40 " kg" 0 -> "40 kg".
@export var stat_base := 100.0
@export var stat_unit := "%"
@export var stat_decimals := 0


func cost_for_level(level: int) -> float:
	return base_cost * pow(cost_growth, level)


func apply(base: float, level: int) -> float:
	if mode == Mode.ADD:
		return base + per_level * level
	return base * pow(per_level, level)


## The stat at `level` with its unit, e.g. "52 kg". stat_base is in the same units as the value
## the game applies the upgrade to, so this is what the game uses.
func describe_value(level: int) -> String:
	return "%s%s" % [String.num(apply(stat_base, level), stat_decimals), stat_unit]


## Short text for the effect of the next level, e.g. "+30%" or "+0.3".
func describe_step() -> String:
	if mode == Mode.ADD:
		return "+%s" % String.num(per_level, 2)
	return "+%d%%" % roundi((per_level - 1.0) * 100.0)
