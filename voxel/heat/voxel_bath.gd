class_name VoxelBath
extends RefCounted
## A pool of liquid heat, like molten metal in a crucible: the settings for
## VoxelBody.apply_bath_heat(). Each voxel's heat moves towards a target set by its height
## relative to the surface (Newton heating, slowed by the body's heat resistance):
## - submerged: target = submerged_target + depth_target * depth, at submerged_rate
## - above:     target = radiant_target * exp(-height / radiant_falloff), at radiant_rate
## Heat 1 melts a voxel. The owner may change the settings between calls (per body, per tick).

## World height of the liquid surface.
var surface_y := 0.0
## Heat target just below the surface.
var submerged_target := 1.15
## Extra heat target per meter below the surface.
var depth_target := 3.0
## How quickly submerged voxels approach their target, per second.
var submerged_rate := 0.45
## Heat target just above the surface.
var radiant_target := 0.65
## How quickly radiant heat fades with height above the surface, in meters.
var radiant_falloff := 0.3
var radiant_rate := 0.4
## Voxels up to this far above the surface are heated as if submerged (the melt creeps up the
## sides), so thin floating scraps still melt. Buoyancy counts only truly submerged voxels.
var wetted_height := 0.0


## What one apply_bath_heat() call did to one chunk.
class Result:
	## Grid indices of the voxels that melted (already removed from the body).
	var melted := PackedInt32Array()
	## Voxels below the surface, and the sum of their cell coordinates (for buoyancy).
	var submerged_count := 0
	var submerged_sum := Vector3.ZERO
