@tool
class_name BlastDef
extends Resource
## How big and how bad a blast is. Used by Blast.detonate(); one resource per kind of bang.

## Reach of the push, heat and screen shake (meters).
@export var radius := 2.0
## Crater: voxels this close to the center are blown away (meters).
@export var crater_radius := 0.1
## Extra smaller craters around the first, for a jagged hole.
@export_range(0, 16) var crater_lumps := 4
## Fragments thrown every way: each punches a hole into what it hits first, within `radius`.
@export_range(0, 200) var fragments := 0
@export var fragment_radius := 0.03
## What is brittle (concrete, glass, wood) breaks into chunks this close to the center (meters).
@export var shatter_radius := 0.0
## Size of a chunk near the center (meters); they get bigger towards shatter_radius.
@export var chunk_size := 0.14
## Most chunks one blast makes, over everything it hits: each is a body of its own.
@export_range(0, 200) var max_chunks := 40
## Push at the center (N·s), fading to nothing at `radius`.
@export var impulse := 30.0
## Cap on the speed change the push gives a body (m/s), so light scraps don't vanish.
@export var max_speed_change := 16.0
## Heat at the center (1 = melting a thin sheet), fading to nothing at heat_radius.
@export var heat := 0.8
@export var heat_radius := 0.6
## Pressure added to hazards at the center (1 sets them off), fading with distance.
@export var chain_pressure := 1.0
## Size of the fireball, smoke and sparks (1 = a gas can).
@export var visual_scale := 1.0
## Heard at the center. The bigger visual_scale is, the lower and louder it plays.
@export var sound: SoundCue
## Fireball and smoke. Off: a pop with only sparks and a flash (a picture tube imploding, a
## capacitor discharging).
@export var fire := true
## Colour of the flash of light.
@export var flash_color := Color(1.0, 0.7, 0.35)
## Screen shake for a player at the center; fades out to three times `radius`.
@export_range(0.0, 1.0) var shake := 0.5
