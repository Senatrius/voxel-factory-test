@tool
class_name TicketFeature
extends PropFeature
## The prop is a blueprint ticket: E puts it in the player's pocket (see Tickets).

@export var blueprint: Blueprint


## Whether things of this preset are tickets.
static func is_ticket(preset: VoxelBodyPreset) -> bool:
	var prop := preset as ScrapPreset
	return prop != null and prop.features.any(func(feature: PropFeature) -> bool: return feature is TicketFeature)


func apply(body: VoxelBody) -> void:
	var ticket := TicketCollectible.new()
	# The name other systems know pocketable things by (containers, the drone).
	ticket.name = "Collectible"
	ticket.blueprint = blueprint
	attach(body, ticket)
	ticket.position = body.get_extent() * 0.5
