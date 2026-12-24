@abstract
class_name ScannerMode
extends Node3D
## One mode of the ScannerTool: draws an overlay in the world while it is the current mode and
## the scanner is out. Subclasses build their overlay in _on_enter() and tear it down in
## _on_exit(); the node is top level (world space) and only visible while in use.

## Name shown on the HUD ("Wires").
@export var display_name := "Mode"
## What the player needs for this mode (UnlockId); empty: comes with the scanner.
@export var unlock: StringName

## The scanner this mode belongs to (set by it).
var scanner: ScannerTool


func _init() -> void:
	top_level = true


func enter() -> void:
	global_transform = Transform3D.IDENTITY
	visible = true
	_on_enter()


func exit() -> void:
	visible = false
	_on_exit()


## Whether this mode is showing now.
func is_showing() -> bool:
	return visible


@abstract func _on_enter() -> void


@abstract func _on_exit() -> void
