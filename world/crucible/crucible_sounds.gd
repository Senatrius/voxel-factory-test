class_name CrucibleSounds
extends Node3D
## The melt bubbles all the time, and sizzles louder the faster something melts in it.

@export var crucible: Crucible
@export var bubbling: MachineSound
@export var sizzling: MachineSound
## Melting speed that sizzles at full level (kg/s).
@export var full_rate := 4.0


func _ready() -> void:
	bubbling.running = true


func _process(_delta: float) -> void:
	var rate := crucible.get_melt_rate() / full_rate
	sizzling.running = rate > 0.01
	sizzling.intensity = sqrt(clampf(rate, 0.0, 1.0))
