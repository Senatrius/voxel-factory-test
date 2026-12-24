class_name ScrapHeapLayout
extends Resource
## How the things in a ScrapHeap lie, settled beforehand (settle_heaps.tscn): what, and where
## from the heap, the lowest first.

@export var presets: Array[VoxelBodyPreset] = []
@export var places: Array[Transform3D] = []
