@tool
class_name VoxelPart
extends Resource
## A named group of voxels inside an object (a compressor, a motor). Assigned per palette colour
## in a VoxelModelSource; all voxels with those colours form the part. Bodies count how much of
## each part they still hold (VoxelBody.get_part_integrity). Games extend it with their own data
## (see ScrapPart).

@export var display_name := "Part"
