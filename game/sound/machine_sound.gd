class_name MachineSound
extends Node3D
## The sound of something that runs: a start, a loop, a stop, each fading into the next. Set
## `running` and it does the rest, however quickly it is switched on and off. Without a start or
## a stop stream the loop fades in or out by itself (a hum, a flame).
##
## The loop needs no loop point: near its end it is started again underneath and the two are
## cross-faded. A stream that loops by itself (its import settings) is left to it.
##
## All fades are equal-power: what goes out and what comes in add up to an even loudness.

## More players than this at once (someone hammering the switch): the quietest is reused.
const MAX_VOICES := 6
## `intensity` follows its target at this rate per second, so jumps don't crackle.
const INTENSITY_RATE := 10.0

@export var loop_stream: AudioStream
## Runs up to the loop. Optional.
@export var start_stream: AudioStream
## Follows the loop. Optional.
@export var stop_stream: AudioStream

@export_group("Fades")
## When the loop starts to come in, in seconds into the start sound.
@export var loop_from := 2.5
## Seconds the start and the loop overlap.
@export var start_fade := 1.4
## Seconds the loop overlaps itself where it starts over.
@export var seam_fade := 2.0
## Seconds the loop (or the start, if stopped early) fades under the stop sound.
@export var stop_fade := 1.0
## The loop's fades when there is no start or stop stream.
@export var fade_in := 0.15
@export var fade_out := 0.25

@export_group("Level")
@export_range(-60.0, 12.0, 0.1, "suffix:dB") var volume_db := 0.0
## On top of volume_db, to even out the three recordings.
@export_range(-24.0, 12.0, 0.1, "suffix:dB") var start_db := 0.0
@export_range(-24.0, 12.0, 0.1, "suffix:dB") var loop_db := 0.0
@export_range(-24.0, 12.0, 0.1, "suffix:dB") var stop_db := 0.0
@export_range(0.25, 4.0, 0.01) var pitch := 1.0
@export_enum("Machines", "World", "Tools", "Interface") var bus := "Machines"

@export_group("Place")
## Off: the same everywhere, for something in the player's hands.
@export var positional := true
## Full level up to here, fading beyond (m).
@export var unit_size := 3.0
@export var max_distance := 40.0

@export_group("Control")
## Runs while it is visible in the tree: for a node that something shows and hides (steam from a
## valve), and for effects that exist only while they sound.
@export var follow_visibility := false

var running := false:
	set(value):
		set_running(value)
	get:
		return _running
## Loudness of the loop, 0..1: how hard it works.
var intensity := 1.0

var _running := false
var _voices: Array[Voice] = []
## The voice of the start sound while the loop hasn't come in yet, and the loop's newest.
var _starting: Voice
var _looping: Voice
var _level := 1.0


func _ready() -> void:
	set_process(not _voices.is_empty())
	if follow_visibility:
		visibility_changed.connect(_follow_visibility)
		_follow_visibility()


## Starts or stops it. animate false: it was already running (a level that loads), so no start
## or stop sound, just the loop fading in or out.
func set_running(value: bool, animate := true) -> void:
	if value == _running:
		return
	_running = value
	if value:
		_start(animate)
	else:
		_stop(animate)
	set_process(true)


## Whether the start sound is still playing on its own.
func is_starting() -> bool:
	return _starting != null


## Whether the loop is in (or coming in).
func is_looping() -> bool:
	return _looping != null


## Players in use right now.
func count_voices() -> int:
	return _voices.reduce(func(count: int, voice: Voice) -> int: return count + int(voice.player.playing), 0)


func _process(delta: float) -> void:
	_level = move_toward(_level, clampf(intensity, 0.0, 1.0), INTENSITY_RATE * delta)
	if _starting != null and (not _starting.player.playing or _starting.player.get_playback_position() >= loop_from):
		_starting.fade_to(0.0, start_fade)
		_starting = null
		_begin_loop(start_fade)
	elif _looping != null:
		_watch_seam()
	var active := false
	for voice in _voices:
		if not voice.player.playing:
			continue
		if voice.step(delta):
			voice.player.stop()
			continue
		active = true
		_apply_level(voice)
	if not active and not _running:
		set_process(false)


func _start(animate: bool) -> void:
	_fade_all(minf(stop_fade, 0.5))
	_level = clampf(intensity, 0.0, 1.0)
	if animate and start_stream != null:
		_starting = _play(start_stream, start_db)
		_starting.gain = 1.0
		_starting.goal = 1.0
		_apply_level(_starting)
	else:
		_begin_loop(fade_in)


func _stop(animate: bool) -> void:
	# Stopped before it got going: the stop sound is as quiet as it was.
	var reached := 1.0
	if _starting != null:
		reached = clampf(_starting.player.get_playback_position() / maxf(loop_from, 0.01), 0.2, 1.0)
	_starting = null
	_looping = null
	if not animate or stop_stream == null:
		_fade_all(fade_out)
		return
	_fade_all(stop_fade)
	var voice := _play(stop_stream, stop_db + linear_to_db(reached))
	voice.gain = 1.0
	voice.goal = 1.0
	_apply_level(voice)


func _begin_loop(fade: float) -> void:
	if loop_stream == null:
		return
	_looping = _play(loop_stream, loop_db)
	_looping.loops = true
	_looping.fade_to(1.0, fade)
	_apply_level(_looping)


## Starts the loop over under its own end.
func _watch_seam() -> void:
	if _loops_by_itself(loop_stream):
		return
	var length := loop_stream.get_length()
	var overlap := minf(seam_fade * pitch, length * 0.45)
	var player := _looping.player
	if player.playing and player.get_playback_position() < length - overlap:
		return
	_looping.fade_to(0.0, overlap / pitch)
	_begin_loop(overlap / pitch)


func _fade_all(seconds: float) -> void:
	for voice in _voices:
		if voice.player.playing:
			voice.fade_to(0.0, seconds)


func _play(stream: AudioStream, level_db: float) -> Voice:
	var voice := _free_voice()
	voice.level_db = level_db
	voice.gain = 0.0
	voice.goal = 0.0
	voice.loops = false
	var player := voice.player
	player.stream = stream
	player.pitch_scale = pitch
	player.bus = bus
	player.unit_size = unit_size
	player.max_distance = max_distance
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE if positional \
			else AudioStreamPlayer3D.ATTENUATION_DISABLED
	player.panning_strength = 1.0 if positional else 0.0
	player.play()
	return voice


func _free_voice() -> Voice:
	var quietest: Voice = null
	for voice in _voices:
		if not voice.player.playing:
			return voice
		if quietest == null or voice.gain < quietest.gain:
			quietest = voice
	if _voices.size() >= MAX_VOICES:
		return quietest
	var voice := Voice.new()
	voice.player = AudioStreamPlayer3D.new()
	add_child(voice.player)
	_voices.append(voice)
	return voice


func _apply_level(voice: Voice) -> void:
	var gain := sin(voice.gain * PI * 0.5) * (_level if voice.loops else 1.0)
	Sounds.set_level(voice.player, volume_db + voice.level_db + linear_to_db(maxf(gain, 0.0001)))


func _follow_visibility() -> void:
	set_running(is_visible_in_tree())


static func _loops_by_itself(stream: AudioStream) -> bool:
	var wav := stream as AudioStreamWAV
	if wav != null:
		return wav.loop_mode != AudioStreamWAV.LOOP_DISABLED
	return stream != null and &"loop" in stream and stream.get(&"loop")


## One player and its fade.
class Voice:
	var player: AudioStreamPlayer3D
	var level_db := 0.0
	var loops := false
	## Where the fade is (0..1, before the equal-power curve) and where it goes.
	var gain := 0.0
	var goal := 0.0
	var rate := 0.0

	func fade_to(value: float, seconds: float) -> void:
		goal = value
		rate = 1.0 / maxf(seconds, 0.001)

	## Moves the fade on. True once it has faded out.
	func step(delta: float) -> bool:
		gain = move_toward(gain, goal, rate * delta)
		return goal <= 0.0 and gain <= 0.0
