@tool
class_name VoxelTerrainKind
extends Resource
## One kind of ground: asphalt, dirt, rock.

@export var title := ""
@export var color := Color(0.4, 0.4, 0.4)
@export_range(0.0, 1.0) var roughness := 0.9
## How much one voxel differs from the next.
@export_range(0.0, 1.0) var grain := 0.2
## How much the map's tone (its green channel) lightens and darkens it.
@export_range(0.0, 1.0) var tone := 0.5
## Standing water: 1 is a mirror with nothing of the grain left.
@export_range(0.0, 1.0) var wet := 0.0
