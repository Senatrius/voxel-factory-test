@tool
class_name ScrapPreset
extends VoxelBodyPreset
## A piece of junk the player can cut up and sell: a voxel preset plus its scrap price, and
## features that come with it (contents, doors, working devices).

## Melt price per kilogram of the default material (ScrapMaterial multiplies it per voxel).
@export var value_per_kg := 1.0
## Added to every spawned object, in order. See PropFeature.
@export var features: Array[PropFeature] = []


func prewarm() -> void:
	super()
	for feature in features:
		if feature != null:
			feature.prewarm()


func _on_placed(body: VoxelBody) -> void:
	for feature in features:
		if feature != null:
			feature.apply(body)
