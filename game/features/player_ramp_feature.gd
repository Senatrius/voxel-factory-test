@tool
class_name PlayerRampFeature
extends PropFeature
## A smooth ramp only the player walks on (PhysicsLayers.PLAYER_CLIP), laid over a prop's
## stairs: the player's controller has no step-up, and a ramp is how games usually do stairs.
## Props still land on the real voxel steps. The ramp runs across the prop's whole width (X),
## climbing in its Y-Z plane, with its top LIFT above the line from `from_voxels` to
## `to_voxels`: put that line through the step nosings so the player never touches the steps.

## A slab this thick (m) under the walking surface.
const THICKNESS := 0.04
## Height (m) of the walking surface above the nosing line.
const LIFT := 0.01

## Start and end of the line under the ramp, as (z, y) in voxels of the model. May reach past
## the model (a ramp that starts on the floor in front of the first step).
@export var from_voxels := Vector2.ZERO
@export var to_voxels := Vector2.ZERO
## Side margins (voxels) kept clear of the ramp at each edge of the width (the stringers).
@export var side_margin := 2.0


func apply(body: VoxelBody) -> void:
	var size := body.voxel_size
	var start := Vector3(0.0, from_voxels.y, from_voxels.x) * size
	var end := Vector3(0.0, to_voxels.y, to_voxels.x) * size
	var along := end - start
	if along.length() < 0.001:
		return
	var width := body.get_extent().x - side_margin * 2.0 * size
	var direction := along.normalized()
	var normal := Vector3.RIGHT.cross(direction).normalized()
	if normal.y < 0.0:
		normal = -normal
	var shape := BoxShape3D.new()
	shape.size = Vector3(width, THICKNESS, along.length())
	var collision := CollisionShape3D.new()
	collision.shape = shape
	var ramp := StaticBody3D.new()
	ramp.name = "PlayerRamp"
	ramp.collision_layer = PhysicsLayers.PLAYER_CLIP
	ramp.collision_mask = 0
	ramp.add_child(collision)
	var centre := (start + end) * 0.5 + Vector3(body.get_extent().x * 0.5, 0.0, 0.0) \
			+ Vector3.UP * LIFT - normal * THICKNESS * 0.5
	ramp.transform = Transform3D(Basis(Vector3.RIGHT, normal, direction), centre)
	body.add_child(ramp)
