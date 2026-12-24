@tool
class_name VoxelWear
extends Resource
## How a kind of surface ages: whether it rusts, chips, tarnishes, how dirty it gets.
## VoxelWeathering decides where wear starts (crevices, seams, the bottom, edges) and how much
## there is of it; this decides what it does to one material. Set on a VoxelPaletteGroup or a
## VoxelMaterial; surfaces without one age as painted steel (the defaults here).

## A coat over bare metal: worn edges chip, and cuts show bare metal inside (the weathering
## style's bare_metal). Off: the voxel's own colour goes all the way through.
@export var painted := true
## How readily it rusts, times the style's rust. 0: never.
@export_range(0.0, 2.0, 0.01) var rust := 1.0
## Corrosion that isn't rust, in the places rust would start: green on copper, white on zinc
## and aluminium. 0: none.
@export_range(0.0, 1.0, 0.01) var patina := 0.0
@export var patina_color := Color(0.45, 0.6, 0.52)
## How strongly rust running down from above stains it.
@export_range(0.0, 1.0, 0.01) var stain := 1.0
## How dirty it gets, times the style's grime.
@export_range(0.0, 2.0, 0.01) var grime := 1.0
