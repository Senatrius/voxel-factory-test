class_name ExplosionEffect
extends Node3D
## Fireball, smoke, sparks and a flash of light, sized by `size` (1 = a fuel can). The particle
## systems and light are authored in explosion.tscn at size 1; this scales them, fires them once
## and frees itself when everything has faded. Smoke starts a moment after the fireball, so it
## rises out of it instead of covering it.
##
## Fire and sparks are additive CPUParticles3D; the smoke is alpha-blended GPUParticles3D.

## Seconds before the smoke starts.
const SMOKE_DELAY := 0.15

## Set before adding to the tree.
var size := 1.0
## Fireball and smoke; off leaves sparks and the flash (see BlastDef.fire).
var fire := true
var flash_color := Color(1.0, 0.7, 0.35)

@onready var _fireball: CPUParticles3D = $Fireball
@onready var _smoke: GPUParticles3D = $Smoke
@onready var _sparks: CPUParticles3D = $Sparks
@onready var _flash: OmniLight3D = $Flash


func _ready() -> void:
	# Big blasts get bigger particles and more of them, but not proportionally more.
	var count_scale := clampf(sqrt(size), 0.5, 3.0)
	for particles: CPUParticles3D in [_fireball, _sparks]:
		particles.amount = maxi(int(particles.amount * count_scale), 4)
		particles.emission_sphere_radius *= size
		particles.scale_amount_min *= size
		particles.scale_amount_max *= size
		particles.initial_velocity_min *= sqrt(size)
		particles.initial_velocity_max *= sqrt(size)
		particles.restart()
	_scale_smoke(count_scale)
	if fire:
		get_tree().create_timer(SMOKE_DELAY, false).timeout.connect(_smoke.restart)
	else:
		_fireball.emitting = false
		_fireball.visible = false
		_smoke.visible = false
	_flash.light_color = flash_color
	_flash.omni_range *= size
	_flash.light_energy *= sqrt(size)
	var fade := create_tween()
	fade.tween_property(_flash, "light_energy", 0.0, 0.35 * clampf(sqrt(size), 1.0, 2.0)) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)
	var life := maxf(_smoke.lifetime + SMOKE_DELAY, maxf(_fireball.lifetime, _sparks.lifetime))
	get_tree().create_timer(life + 0.2, false).timeout.connect(queue_free)


func _scale_smoke(count_scale: float) -> void:
	# The process material is shared by every explosion; scale a copy.
	var process := (_smoke.process_material as ParticleProcessMaterial).duplicate() as ParticleProcessMaterial
	process.emission_sphere_radius *= size
	process.scale_min *= size
	process.scale_max *= size
	process.initial_velocity_min *= sqrt(size)
	process.initial_velocity_max *= sqrt(size)
	_smoke.process_material = process
	_smoke.amount = maxi(int(_smoke.amount * count_scale), 4)
	_smoke.lifetime *= clampf(sqrt(size), 1.0, 2.0)
	_smoke.visibility_aabb = _smoke.visibility_aabb.grow(size * 2.0)
