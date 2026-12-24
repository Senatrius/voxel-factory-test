@tool
class_name TorchTip
extends Resource
## A tip for the cutting torch (TorchTool.tips), switched with the tool mode action (R).
## strip_width 0: a round flame, the torch's own scaled by the tip. Above 0: a
## flat strip like a laser cleaner, a row of parallel beams across the view that each heat a
## shallow spot where they meet a surface, so it peels the outer layer off whatever it sweeps.

@export var display_name := "Standard tip"
## What the player must own to use it (UnlockId). Empty: always available.
@export var unlock: StringName
@export_group("Round flame")
## Width of the heated spot and its soft edge, and how deep it reaches, relative to the torch's
## own flame. Narrow and shallow: a thin cut that leaves what is next to and behind it alone.
@export_range(0.1, 3.0, 0.05) var flame_width := 1.0
@export_range(0.1, 3.0, 0.05) var flame_depth := 1.0
@export_group("Strip")
## Width of the strip across the view (meters). 0 = round flame.
@export_range(0.0, 1.0, 0.01, "or_greater") var strip_width := 0.0
## Beams across the strip. More = an even edge, more rays a frame.
@export_range(2, 32) var strip_rays := 9
## How far past the surface each beam heats, in the body's voxels: 1 takes one layer a pass.
@export_range(0.25, 8.0, 0.05) var depth_voxels := 1.0
## Heated radius around each beam, and how fast heat fades from it, in voxels.
@export_range(0.25, 8.0, 0.05) var heat_radius_voxels := 1.0
@export_range(0.0, 8.0, 0.05) var heat_spread_voxels := 0.5
@export_group("Heat")
## Heat (per beam, for a strip) relative to the torch's heat rate (Torch power upgrade included).
@export_range(0.0, 4.0, 0.05) var heat_multiplier := 1.0
## Heat on salvageable parts (ScrapPart) relative to everything else: below 1, a sweep strips
## a casing and only scorches what is inside.
@export_range(0.0, 1.0, 0.01) var part_heat := 1.0
@export_group("")
## The strip can be turned between horizontal and vertical (ROTATE_TOOL).
@export var rotatable := true
@export var beam_color := Color(1.0, 0.35, 0.2)


func is_strip() -> bool:
	return strip_width > 0.0
