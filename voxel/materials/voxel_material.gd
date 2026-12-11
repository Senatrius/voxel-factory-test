@tool
class_name VoxelMaterial
extends Resource
## What a voxel is made of, as far as the voxel engine cares: how it takes heat and how it
## weathers. Assigned per palette colour in a VoxelModelSource. Games extend it with their own
## data (see ScrapMaterial).

@export var display_name := "Steel"
## Multiplies the body's heat_resistance: higher is harder to cut and melt.
@export var heat_resistance_multiplier := 1.0
## False for things that don't rust (copper, aluminium, plastic, glass): weathering leaves
## their colours alone.
@export var rusts := true
