class_name GasJetEffect
extends Node3D
## A burning gas jet along -Z: flame particles and a flickering light.

@export var light: OmniLight3D
@export var flicker := 0.35

var _base_energy := 1.0


func _ready() -> void:
	if light != null:
		_base_energy = light.light_energy


func _process(_delta: float) -> void:
	if light != null:
		light.light_energy = _base_energy * (1.0 + randf_range(-flicker, flicker))
