@tool
class_name SpawnTableEntry
extends Resource
## One preset in a SpawnTable and how often it comes up relative to the others.

@export var preset: VoxelBodyPreset
@export_range(0.0, 100.0, 0.05, "or_greater") var weight := 1.0
