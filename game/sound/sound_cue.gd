class_name SoundCue
extends Resource
## One sound of the game and how it plays: what, how loud, how far it carries, how often. Played
## with Sounds.play() and Sounds.play_at(). Cues are resources in data/sounds/; to change a sound,
## give its cue another stream. For several takes of one sound use an AudioStreamRandomizer: it
## picks one at random and varies the pitch.

@export var stream: AudioStream
## Level within `unit_size` of it (anywhere, when played with no position).
@export_range(-60.0, 12.0, 0.1, "suffix:dB") var volume_db := 0.0
@export_enum("World", "Machines", "Tools", "Interface") var bus := "World"

@export_group("Distance")
## Full level up to here, fading beyond (m).
@export var unit_size := 3.0
## Not heard (or played) past this (m).
@export var max_distance := 40.0

@export_group("Limits")
## This many at once; one more takes the place of the oldest.
@export_range(1, 16) var max_voices := 4
## Not again within this many seconds of the last one.
@export var min_interval := 0.05
