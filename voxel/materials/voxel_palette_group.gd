@tool
class_name VoxelPaletteGroup
extends Resource
## Some slots of a VoxelPalette that mean the same thing: copper, painted steel, glass, lights.

@export var title := ""
## The slots (as numbered in MagicaVoxel, from 1). Their twins (slot + 128) belong too.
@export var slots := PackedInt32Array()
## What these voxels are made of. None: the object's default (steel).
@export var material: VoxelMaterial
## How they age. None: the material's own wear, else painted steel.
@export var wear: VoxelWear
## Weathering leaves them alone: glass, labels, lights.
@export var clean := false
## Light they give off (0: none). Machines on the power network switch it with their power.
@export_range(0.0, 16.0, 0.1) var glow := 0.0


func get_wear() -> VoxelWear:
	if wear != null:
		return wear
	return material.wear if material != null else null
