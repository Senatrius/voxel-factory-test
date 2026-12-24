class_name ImpactSounds
extends Node
## Clangs for things that fall: pieces cut loose, whatever the player lets go of. It watches their
## speed instead of asking the physics for contacts, which every body in a pile would pay for: a
## sudden change of velocity is a hit. Only a few bodies at a time, each for a few seconds.

@export var cue: SoundCue
## Change of velocity in one physics step that counts as a hit, and the one that is as loud as it
## gets (m/s).
@export var soft_hit := 1.2
@export var hard_hit := 7.0
## How much quieter the softest hit is than the hardest.
@export var soft_db := -20.0

const MAX_WATCHED := 24
const WATCH_SECONDS := 6.0

var _watched: Array[Fall] = []


func _ready() -> void:
	set_physics_process(false)


func watch(body: VoxelBody) -> void:
	if body == null:
		return
	ignore(body)
	if _watched.size() >= MAX_WATCHED:
		_watched.remove_at(0)
	_watched.append(Fall.new(body))
	set_physics_process(true)


func ignore(body: VoxelBody) -> void:
	for i in range(_watched.size() - 1, -1, -1):
		if not is_instance_valid(_watched[i].body) or _watched[i].body == body:
			_watched.remove_at(i)


func count_watched() -> int:
	return _watched.size()


## Heavier things ring louder and lower.
static func loudness_of(mass: float) -> float:
	return clampf(linear_to_db(mass / 20.0) * 0.35, -12.0, 3.0)


static func pitch_of(mass: float) -> float:
	return clampf(pow(10.0 / maxf(mass, 0.01), 0.14), 0.65, 1.7)


func _physics_process(delta: float) -> void:
	for i in range(_watched.size() - 1, -1, -1):
		var fall := _watched[i]
		if not is_instance_valid(fall.body) or not fall.body.is_inside_tree() or fall.body.freeze \
				or fall.left <= 0.0 or (fall.body.sleeping and fall.left < WATCH_SECONDS - 0.5):
			_watched.remove_at(i)
			continue
		fall.left -= delta
		var velocity := fall.body.linear_velocity
		var change := (velocity - fall.velocity).length()
		# The first step only tells how fast it already goes (a piece starts with its body's speed).
		if fall.known and change >= soft_hit:
			var force := clampf(inverse_lerp(soft_hit, hard_hit, change), 0.0, 1.0)
			Sounds.play_at(cue, fall.body.global_transform * fall.body.center_of_mass,
					lerpf(soft_db, 0.0, sqrt(force)) + loudness_of(fall.body.mass), pitch_of(fall.body.mass))
		fall.velocity = velocity
		fall.known = true
	if _watched.is_empty():
		set_physics_process(false)


class Fall:
	var body: VoxelBody
	var velocity := Vector3.ZERO
	var known := false
	var left := WATCH_SECONDS

	func _init(watched: VoxelBody) -> void:
		body = watched
