@tool
class_name SlidingPanelFeature
extends PropFeature
## A panel that slides off: E slides it `slide_voxels` along the model's axes, following the
## prop, then lets it go to fall away (a PC's side panel). Until then it is part of the prop's
## body, so cutting it works as usual. It can't be put back.

## The panel: a part of the model, mapped in the preset's source.
@export var panel_part: VoxelPart
## How far it slides before it comes free, in voxels along the model's axes.
@export var slide_voxels := Vector3(0, 0, -3)
@export var slide_time := 0.4
## Velocity it gets, on top of the prop's, when it comes free (model axes, m/s): a nudge away
## from the prop so it tips off.
@export var release_velocity := Vector3(-0.3, 0.0, 0.0)
## Spin it gets when it comes free (model axes, rad/s), so a tall panel tips over instead of
## standing on its edge against the prop.
@export var release_spin := Vector3.ZERO
@export var prompt := "Slide off"


func apply(body: VoxelBody) -> void:
	if body.tags == null or panel_part == null or body.tags.parts.find(panel_part) <= 0:
		return
	var panel := SlidingPanel.new()
	panel.name = "SlidingPanel"
	panel.panel_part = panel_part
	panel.slide = slide_voxels * body.voxel_size
	panel.slide_time = slide_time
	panel.release_velocity = release_velocity
	panel.release_spin = release_spin
	panel.prompt = prompt
	attach(body, panel)


## Nothing once it has come off: the panel is an ordinary piece by then.
func save_state(body: VoxelBody, _context: SaveContext) -> Variant:
	for node in find_nodes(body):
		if not (node as SlidingPanel).is_done():
			return {}
	return null
