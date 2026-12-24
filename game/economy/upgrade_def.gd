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
## The value is a share (0.5 = half): steps are shown as percent.
@export var is_share := false


func cost_for_level(level: int) -> float:
	return base_cost * pow(cost_growth, level)


func apply(base: float, level: int) -> float:
	if mode == Mode.ADD:
		return base + per_level * level
	return base * pow(per_level, level)


## Short text for the effect of the next level, e.g. "+30%" or "+0.3".
func describe_step() -> String:
	if mode == Mode.ADD and not is_share:
		return "%+.2f" % per_level
	if mode == Mode.ADD:
		return "%+d%%" % roundi(per_level * 100.0)
	return "%+d%%" % roundi((per_level - 1.0) * 100.0)
