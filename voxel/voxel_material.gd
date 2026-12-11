@tool
class_name VoxelMaterial
extends Resource
## What a voxel is made of. Assigned per palette colour in a model source.

@export var display_name := "Steel"
## Multiplies the body's value_per_kg for voxels of this material (crucible and slag).
## 0 for things that just burn off, like rubber or plastic.
@export var value_multiplier := 1.0
## Multiplies the body's heat_resistance: higher is harder to cut and melt.
@export var heat_resistance_multiplier := 1.0
## False for things that don't rust (copper, aluminium, plastic, glass): weathering leaves
## their colours alone.
@export var rusts := true
