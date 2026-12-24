@tool
@abstract
class_name PropFeature
extends Resource
## Something a prop gets when it spawns, on top of its voxels: what is inside it, a door that
## opens, a working device. Add features to a ScrapPreset; each runs once per spawned object.


## On a node a feature added to a body: the feature.
const FEATURE_META := &"prop_feature"


## Adds the feature to a freshly placed body.
@abstract func apply(body: VoxelBody) -> void


## What of it sits somewhere on the model, for the Voxel Prop panel to show and move:
## { title, property (a Vector3 in voxels), and optionally scene and yaw_degrees (what goes
## there), or part, axis and degrees (a door: its part, hinge line and how far it opens) }.
func get_placements() -> Array[Dictionary]:
	return []


## What to save of this feature on `body`: a Dictionary of plain values (no objects), or null when
## the body carries nothing of it (a piece, a broken door). The default is for features without
## any state: they are simply applied again.
func save_state(body: VoxelBody, _context: SaveContext) -> Variant:
	return {} if not find_nodes(body).is_empty() else null


## Puts the feature back on a body rebuilt from a save, from what save_state() gave.
func load_state(body: VoxelBody, _state: Dictionary, _context: SaveContext) -> void:
	apply(body)


## Adds a node this feature works through to the body. Use this in apply(): find_nodes() finds
## the node again, also after it moved to a piece (a door's hinge).
func attach(body: VoxelBody, node: Node, readable_name := false) -> void:
	node.set_meta(FEATURE_META, self)
	body.add_child(node, readable_name)


## The nodes of this feature on the body.
func find_nodes(body: VoxelBody) -> Array[Node]:
	var out: Array[Node] = []
	for child in body.get_children():
		if not child.is_queued_for_deletion() and child.has_meta(FEATURE_META) \
				and child.get_meta(FEATURE_META) == self:
			out.append(child)
	return out


## Does slow set-up work now (e.g. while loading). Optional.
func prewarm() -> void:
	pass
