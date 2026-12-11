class_name CameraShake
extends Node
## Trauma-based screen shake for a Camera3D (the usual approach: shake grows with trauma squared,
## trauma decays over time). Add as a child of the camera; call add_trauma().

## Trauma lost per second.
@export var decay := 1.4
@export var max_offset := 0.12
@export var max_roll_degrees := 4.0
@export var frequency := 22.0

var trauma := 0.0

var _camera: Camera3D
var _noise := FastNoiseLite.new()
var _time := 0.0


func _ready() -> void:
	_camera = get_parent() as Camera3D
	_noise.frequency = 1.0


func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)


func _process(delta: float) -> void:
	if _camera == null:
		return
	_time += delta * frequency
	trauma = maxf(trauma - decay * delta, 0.0)
	var shake := trauma * trauma
	_camera.h_offset = max_offset * shake * _noise.get_noise_2d(_time, 0.0)
	_camera.v_offset = max_offset * shake * _noise.get_noise_2d(0.0, _time)
	_camera.rotation.z = deg_to_rad(max_roll_degrees) * shake * _noise.get_noise_2d(_time, _time)
