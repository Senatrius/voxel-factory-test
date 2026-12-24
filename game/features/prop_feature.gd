@tool
@abstract
class_name PropFeature
extends Resource
## Something a prop gets when it spawns, on top of its voxels: what is inside it, a door that
## opens, a working device. Add features to a ScrapPreset; each runs once per spawned object.


## Adds the feature to a freshly placed body.
@abstract func apply(body: VoxelBody) -> void


## What of it sits somewhere on the model, for the Voxel Prop panel to show and move:
## { title, property (a Vector3 in voxels), and optionally scene and yaw_degrees (what goes
## there), or part, axis and degrees (a door: its part, hinge line and how far it opens) }.
func get_placements() -> Array[Dictionary]:
	return []


## Does slow set-up work now (e.g. while loading). Optional.
func prewarm() -> void:
	pass
