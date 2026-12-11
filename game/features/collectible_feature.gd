@tool
class_name CollectibleFeature
extends PropFeature
## Small valuables the player pockets with the interact action (a wad of cash) instead of
## carrying them to the parts bin. Pays what the parts bin would: the body's freed parts, so a
## half-burnt wad is worth less and a ruined one nothing.

## Verb shown in the prompt: "[E] Take $25.00".
@export var verb := "Take"


func apply(body: VoxelBody) -> void:
	var collectible := Collectible.new()
	collectible.name = "Collectible"
	collectible.verb = verb
	body.add_child(collectible)
	collectible.position = body.get_extent() * 0.5
