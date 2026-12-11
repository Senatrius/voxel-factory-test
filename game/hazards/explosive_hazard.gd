class_name ExplosiveHazard
extends Hazard
## Goes off in one blast: a fuel can, a gas cylinder. Cutting into it sets it off after a short
## fuse.

@export var blast: BlastDef
## Where the blast happens, in voxels of the model. Negative: the middle of the part.
## (A gas cylinder blasts near its top, so the top comes off.)
@export var blast_point_voxels := Vector3(-1, -1, -1)
## Seconds between a breach and the bang.
@export var breach_fuse := 0.25


func _on_breach(_point: Vector3, _outward: Vector3) -> void:
	if breach_fuse <= 0.0:
		go_off()
	else:
		get_tree().create_timer(breach_fuse, false, true).timeout.connect(go_off)


func _go_off() -> void:
	var point := get_part_center()
	if blast_point_voxels.x >= 0.0:
		point = body.to_global(blast_point_voxels * body.voxel_size)
	Blast.detonate(body.get_parent(), point, blast)
