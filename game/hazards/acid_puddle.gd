class_name AcidPuddle
extends Node3D
## A spreading puddle of acid: grows to max_radius over spread_time, eats a small bite out of
## any voxel body at a random spot in it every bite_interval (up to reach_up above the surface),
## then dries up after duration.

@export var duration := 10.0
@export var max_radius := 0.35
@export var spread_time := 2.0
@export var bite_interval := 0.15
@export var bite_radius := 0.02
## How high above the surface it eats (meters).
@export var reach_up := 0.05
## Seconds it takes to dry up at the end.
@export var dry_time := 1.5

var _age := 0.0
var _timer := 0.0

@onready var _surface: MeshInstance3D = $Surface
@onready var _bubbles: GPUParticles3D = $Bubbles


## Drops the puddle onto whatever is below `point` (ignoring `source`, the leaking body).
func place_below(point: Vector3, source: CollisionObject3D = null) -> void:
	var query := PhysicsRayQueryParameters3D.create(point, point + Vector3.DOWN * 3.0, PhysicsLayers.WORLD)
	if source != null:
		query.exclude = [source.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	global_position = hit.position if not hit.is_empty() else point


## Current radius (meters).
func get_radius() -> float:
	var grown := clampf(_age / spread_time, 0.0, 1.0)
	var left := clampf((duration - _age) / dry_time, 0.0, 1.0)
	return max_radius * sqrt(grown) * left


func _ready() -> void:
	_surface.scale = Vector3(0.001, 1.0, 0.001)


func _physics_process(delta: float) -> void:
	_age += delta
	var radius := get_radius()
	_surface.scale = Vector3(maxf(radius, 0.001), 1.0, maxf(radius, 0.001))
	_bubbles.emitting = _age < duration - dry_time
	_timer -= delta
	if _timer <= 0.0 and radius > 0.01:
		_timer = bite_interval
		_bite(radius)
	if _age >= duration:
		queue_free()


func _bite(radius: float) -> void:
	var angle := randf() * TAU
	var distance := sqrt(randf()) * radius
	var spot := global_position + Vector3(cos(angle) * distance, randf_range(0.005, reach_up), sin(angle) * distance)
	for node in get_tree().get_nodes_in_group(VoxelBody.GROUP):
		var body := node as VoxelBody
		if body == null or body.indestructible or body.is_queued_for_deletion():
			continue
		var extent := body.get_extent()
		var center := body.global_transform * (extent * 0.5)
		if center.distance_to(spot) <= extent.length() * 0.5 + bite_radius:
			body.carve_sphere(spot, bite_radius)
