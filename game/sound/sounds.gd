extends Node
## Autoload "Sounds": plays one-shot sounds (SoundCue) from a pool of players, and applies the
## volume settings to the audio buses. For sounds that go on (an engine, a flame), use a
## MachineSound node.
##
##   Sounds.play(cue)                    anywhere: menus, payoffs
##   Sounds.play_at(cue, position)       from a spot in the world

## At most this many one-shots at once of each kind; past that the oldest is cut off.
const MAX_PLAYERS := 24

const BUSES: Dictionary[StringName, StringName] = {
	GameSettings.MASTER_VOLUME: &"Master",
	GameSettings.EFFECTS_VOLUME: &"Effects",
	GameSettings.INTERFACE_VOLUME: &"Interface",
}

const CLICK := preload("res://data/sounds/ui_click.tres")

var _flat: Array[Voice] = []
var _placed: Array[Voice] = []
var _last_played: Dictionary[SoundCue, float] = {}
var _clock := 0.0
var _hush := 0.0


func _ready() -> void:
	for key in BUSES:
		_apply_volume(key)
	GameSettings.changed.connect(_apply_volume)
	# Every button in the game clicks, on screens in the world and in menus.
	get_tree().node_added.connect(_on_node_added)


func _process(delta: float) -> void:
	_clock += delta
	_hush = maxf(_hush - delta, 0.0)


## Plays a cue with no position. False if it was held back (its limits, or a hush, which menus
## don't mind).
func play(cue: SoundCue, volume_db := 0.0, pitch := 1.0) -> bool:
	if cue == null or cue.stream == null or (_hush > 0.0 and cue.bus != "Interface") or not _is_due(cue):
		return false
	var voice := _take(_flat, cue)
	if voice.player == null:
		voice.player = AudioStreamPlayer.new()
		voice.player.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(voice.player)
	var player := voice.player as AudioStreamPlayer
	player.stream = cue.stream
	player.volume_db = cue.volume_db + volume_db
	player.pitch_scale = pitch
	player.bus = cue.bus
	player.play()
	return true


## Plays a cue at a spot in the world. False if it was held back (its limits, too far away, or a
## hush).
func play_at(cue: SoundCue, position: Vector3, volume_db := 0.0, pitch := 1.0) -> bool:
	if cue == null or cue.stream == null or _hush > 0.0 or not _is_in_reach(cue, position) or not _is_due(cue):
		return false
	var voice := _take(_placed, cue)
	if voice.player == null:
		voice.player = AudioStreamPlayer3D.new()
		add_child(voice.player)
	var player := voice.player as AudioStreamPlayer3D
	player.stream = cue.stream
	player.unit_size = cue.unit_size
	player.max_distance = cue.max_distance
	set_level(player, cue.volume_db + volume_db)
	player.pitch_scale = pitch
	player.bus = cue.bus
	player.global_position = position
	player.play()
	return true


## No one-shots but the menus' for this long: while a level sets itself up, so it doesn't start with
## the noise of everything switching on and settling.
func hush(seconds: float) -> void:
	_hush = maxf(_hush, seconds)


func is_hushed() -> bool:
	return _hush > 0.0


## How many of a cue are playing.
func count_playing(cue: SoundCue) -> int:
	var count := 0
	for voice: Voice in _flat + _placed:
		if voice.cue == cue and voice.player.playing:
			count += 1
	return count


## Sets a 3D player's level. The engine raises sounds nearer than unit_size, however quiet they
## are meant to be, up to max_db; capping that at the level itself makes it the level up close.
static func set_level(player: AudioStreamPlayer3D, volume_db: float) -> void:
	player.volume_db = volume_db
	player.max_db = volume_db


func _is_due(cue: SoundCue) -> bool:
	if _clock - _last_played.get(cue, -INF) < cue.min_interval:
		return false
	_last_played[cue] = _clock
	return true


func _is_in_reach(cue: SoundCue, position: Vector3) -> bool:
	var camera := get_viewport().get_camera_3d()
	return camera == null or camera.global_position.distance_to(position) <= cue.max_distance


## A voice to play the cue with: the cue's own oldest if it has all it may have, else a free one,
## else a new one, else the oldest of all.
func _take(pool: Array[Voice], cue: SoundCue) -> Voice:
	var free: Voice = null
	var oldest: Voice = null
	var oldest_of_cue: Voice = null
	var of_cue := 0
	for voice in pool:
		if not voice.player.playing:
			free = voice
			continue
		if oldest == null or voice.since < oldest.since:
			oldest = voice
		if voice.cue == cue:
			of_cue += 1
			if oldest_of_cue == null or voice.since < oldest_of_cue.since:
				oldest_of_cue = voice
	var voice := free
	if of_cue >= cue.max_voices:
		voice = oldest_of_cue
	elif voice == null and pool.size() >= MAX_PLAYERS:
		voice = oldest
	elif voice == null:
		voice = Voice.new()
		pool.append(voice)
	voice.cue = cue
	voice.since = _clock
	return voice


func _on_node_added(node: Node) -> void:
	var button := node as BaseButton
	if button != null and not button.pressed.is_connected(_click):
		button.pressed.connect(_click)


func _click() -> void:
	play(CLICK)


func _apply_volume(key: StringName) -> void:
	if not BUSES.has(key):
		return
	var bus := AudioServer.get_bus_index(BUSES[key])
	var volume: float = GameSettings.get_value(key)
	AudioServer.set_bus_mute(bus, volume <= 0.0)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(volume, 0.001)))


class Voice:
	var player: Node
	var cue: SoundCue
	var since := 0.0
