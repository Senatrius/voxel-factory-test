class_name TorchSounds
extends Node
## The torch's flame while it burns, and the crackle of metal while it cuts.

@export var torch: TorchTool
@export var flame: MachineSound
@export var cut: MachineSound


func _process(_delta: float) -> void:
	flame.running = torch.firing
	cut.running = torch.power > 0.0
	# Quieter at the end of its reach, silent only when it doesn't cut.
	if torch.power > 0.0:
		cut.intensity = lerpf(0.35, 1.0, torch.power)
