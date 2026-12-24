@tool
class_name ThrowableDef
extends Resource
## Something the player carries by number and throws (ThrowTool): a grenade, a napalm charge.

@export var display_name := "Grenade"
## What is thrown. A FusedCharge attached to it is armed on the way.
@export var preset: VoxelBodyPreset
@export_range(1, 99) var most_carried := 6
## Speed it leaves the hand with (m/s), and how much of it goes upwards.
@export var throw_speed := 12.0
@export_range(0.0, 1.0) var throw_lift := 0.16
@export var throw_sound: SoundCue
