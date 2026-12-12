@tool
class_name LadderFeature
extends PropFeature
## Makes a prop a piece of ladder the player can climb (LadderClimber): a LadderSegment with the
## line the climber's feet follow, the stretch of it this piece covers, and, on a top piece,
## where the climber steps off onto the landing. Pieces stacked on the same line join into one
## ladder. All in voxels of the model, which is upright: the wall is behind (-Z), the climber in
## front (+Z).

## Where the climber stands, as (x, z): in front of the rungs, far enough for the player's
## capsule.
@export var line_voxels := Vector2.ZERO
## The stretch of the line this piece covers (heights of the climber's feet).
@export var bottom_voxels := 0.0
@export var top_voxels := 50.0
## A top piece: the climber steps off at exit_voxels (on the landing, behind the ladder's wall
## line), from the top of the stretch.
@export var has_exit := false
@export var exit_voxels := Vector3.ZERO


func apply(body: VoxelBody) -> void:
	var segment := LadderSegment.new()
	segment.name = "Ladder"
	var size := body.voxel_size
	segment.line = Vector3(line_voxels.x, 0.0, line_voxels.y) * size
	segment.bottom = bottom_voxels * size
	segment.top = top_voxels * size
	segment.has_exit = has_exit
	segment.exit = exit_voxels * size
	body.add_child(segment)
