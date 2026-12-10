class_name MeltTank
extends Area3D
## Melts any loose VoxelBody that falls inside. The tank walls decide what fits.

signal melted(body_name: String, mass_kg: float)

@export var glow: OmniLight3D

var _flash := 0.0


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	if glow != null:
		_flash = maxf(_flash - delta * 2.0, 0.0)
		glow.light_energy = 2.0 + _flash * 6.0 + sin(Time.get_ticks_msec() * 0.004) * 0.3


func _on_body_entered(body: Node3D) -> void:
	var voxel_body := body as VoxelBody
	if voxel_body == null or voxel_body.freeze:
		return
	VoxelStats.melted_kg += voxel_body.mass
	VoxelStats.melted_pieces += 1
	_flash = 1.0
	melted.emit(voxel_body.name, voxel_body.mass)
	voxel_body.queue_free()
