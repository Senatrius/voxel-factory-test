@tool
@abstract
class_name PropFeature
extends Resource
## Something a prop gets when it spawns, on top of its voxels: what is inside it, a door that
## opens, a working device. Add features to a ScrapPreset; each runs once per spawned object.


## Adds the feature to a freshly placed body.
@abstract func apply(body: VoxelBody) -> void


## Does slow set-up work now (e.g. while loading). Optional.
func prewarm() -> void:
	pass
