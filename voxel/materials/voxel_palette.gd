@tool
class_name VoxelPalette
extends Resource
## The one palette every model of the project is painted with, and what each slot means.
##
## In MagicaVoxel a voxel stores a slot number, not a colour, so the project fixes what every
## slot is: its material, how it ages, whether it glows (VoxelPaletteGroup). A model painted
## with it needs no per-model lists; a preset only lists its parts and rare exceptions.
##
## Twins: slot N + 128 is the same colour and material as slot N, a hair lighter. Paint a door,
## a lid or a part that should look like the body around it in the twin, so the game can tell
## them apart.
##
## The project's palette is the resource named by the project setting SETTING.

const SETTING := "voxel/palette/project_palette"
const TWIN_OFFSET := 128
## Colours this close (0..1 per channel) count as the slot's own colour.
const TOLERANCE := 0.012

## Colour per slot; index 0 is empty. Twins are filled in from slots 1-127.
@export var colors := PackedColorArray()
## What each slot is for, for people.
@export var names := PackedStringArray()
@export var groups: Array[VoxelPaletteGroup] = []

static var _project: VoxelPalette
static var _project_path := ""

var _group_of: Array[VoxelPaletteGroup] = []


## The project's palette, or null if none is set.
static func get_project() -> VoxelPalette:
	var path := str(ProjectSettings.get_setting(SETTING, ""))
	if path != _project_path:
		_project_path = path
		_project = load(path) as VoxelPalette if path != "" and ResourceLoader.exists(path) else null
	return _project


static func twin_of(slot: int) -> int:
	return slot + TWIN_OFFSET if slot < TWIN_OFFSET else slot - TWIN_OFFSET


## The group a slot belongs to (twins to their original's), or null.
func get_group(slot: int) -> VoxelPaletteGroup:
	if _group_of.is_empty():
		_group_of.resize(256)
		for group in groups:
			if group == null:
				continue
			for s in group.slots:
				_group_of[s] = group
				if s < TWIN_OFFSET:
					_group_of[s + TWIN_OFFSET] = group
	return _group_of[slot] if slot > 0 and slot < 256 else null


func get_color(slot: int) -> Color:
	return colors[slot] if slot > 0 and slot < colors.size() else Color.MAGENTA


func get_slot_name(slot: int) -> String:
	if slot < names.size() and names[slot] != "":
		return names[slot]
	if slot > TWIN_OFFSET and slot - TWIN_OFFSET < names.size() and names[slot - TWIN_OFFSET] != "":
		return names[slot - TWIN_OFFSET] + " (twin)"
	return "free"


## The slots a model uses whose colour isn't this palette's: painted with another palette.
func get_foreign_slots(model: VoxelModelData) -> PackedInt32Array:
	var out := PackedInt32Array()
	for slot in model.get_used_slots():
		if not matches(slot, model.palette[slot]):
			out.append(slot)
	return out


func matches(slot: int, color: Color) -> bool:
	var own := get_color(slot)
	return absf(own.r - color.r) < TOLERANCE and absf(own.g - color.g) < TOLERANCE \
			and absf(own.b - color.b) < TOLERANCE
