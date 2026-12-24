extends TestCase
## Sounds: the generator's start, loop and stop fade into each other with no gap (measured in
## what the engine really mixes), quick switching and loading behave, one-shots keep to their
## limits, and the moments that should be heard are.

const GENERATOR := preload("res://world/power/generator_device.tscn")
const SECONDS_PER_WINDOW := 0.1

var _capture := AudioEffectCapture.new()


func run() -> void:
	_check_files()
	await _check_generator_mix()
	await _check_machine_sound()
	await _check_one_shots()
	await _check_volumes()
	await _check_yard()


## Every cue has a stream and a bus that exists; every loop loops.
func _check_files() -> void:
	var bad := PackedStringArray()
	for file in ResourceLoader.list_directory("res://data/sounds"):
		var cue := load("res://data/sounds/" + file) as SoundCue
		if cue == null or cue.stream == null or AudioServer.get_bus_index(cue.bus) < 0:
			bad.append(file)
	check(bad.is_empty(), "every cue has a stream and a bus %s" % bad)
	for file in ResourceLoader.list_directory("res://assets/audio/placeholder"):
		if file.contains("_loop") and (load("res://assets/audio/placeholder/" + file) as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_DISABLED:
			bad.append(file)
	check(bad.is_empty(), "every loop loops %s" % bad)


## The generator from its scene, heard by a camera next to it.
func _check_generator_mix() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	var bus := AudioServer.get_bus_index(&"Machines")
	_capture.buffer_length = 20.0
	AudioServer.add_bus_effect(bus, _capture)
	var device := GENERATOR.instantiate()
	var engine := device.get_node("Engine") as MachineSound
	device.remove_child(engine)
	device.free()
	engine.position = Vector3(0, 0, -1.5)
	add_child(engine)
	_capture.clear_buffer()
	engine.running = true
	await _seconds(7.0)
	var levels := _measure()
	note("start to loop, dB: %s" % _describe(levels))
	# Its first half second is a fade-in, and the recordings themselves breathe by several dB.
	var dip := _lowest(levels, 20, levels.size())
	check(dip > -38.0, "no gap from the start into the loop (quietest %.1f dB)" % dip)
	check(engine.is_looping() and not engine.is_starting() and engine.count_voices() == 1, "one voice left, the loop")
	# To just before the loop's end, and over the seam.
	(engine._looping.player as AudioStreamPlayer3D).seek(engine.loop_stream.get_length() - engine.seam_fade - 0.5)
	await frames(4)
	_capture.clear_buffer()
	await _seconds(1.5)
	check(engine.count_voices() == 2, "the loop runs into itself")
	await _seconds(2.5)
	levels = _measure()
	note("over the loop's seam, dB: %s" % _describe(levels))
	check(_lowest(levels, 1, levels.size()) > -36.0, "no gap at the seam (quietest %.1f dB)" % _lowest(levels, 1, levels.size()))
	check(engine.count_voices() == 1, "one voice again after the seam")
	_capture.clear_buffer()
	engine.running = false
	await _seconds(6.5)
	levels = _measure()
	note("loop to stop, dB: %s" % _describe(levels))
	check(_lowest(levels, 0, 20) > -36.0, "no gap from the loop into the stop (quietest %.1f dB)" % _lowest(levels, 0, 20))
	check(levels[levels.size() - 1] < -60.0, "silent once it has stopped")
	check(_capture.get_discarded_frames() == 0, "(nothing lost in the measurement)")
	AudioServer.remove_bus_effect(bus, AudioServer.get_bus_effect_count(bus) - 1)
	engine.queue_free()
	camera.queue_free()


## Switching: early stops, hammering, loading while it runs, visibility.
func _check_machine_sound() -> void:
	var engine := _make_engine()
	engine.running = true
	await _seconds(0.2)
	check(engine.is_starting() and not engine.is_looping(), "it starts with the start sound")
	engine.running = false
	check(not engine.is_starting() and engine.count_voices() == 2, "stopped early: the start fades under the stop sound")
	await _seconds(0.7)
	check(not engine.is_looping(), "and the loop never comes in")
	for i in 20:
		engine.running = i % 2 == 0
		await frames(1)
	check(engine.count_voices() <= MachineSound.MAX_VOICES, "hammering the switch keeps to %d voices" % MachineSound.MAX_VOICES)
	engine.running = true
	await _seconds(3.0)
	check(engine.is_looping() and engine.count_voices() == 1, "and ends in one steady loop")
	engine.set_running(false, false)
	await _seconds(0.6)
	check(engine.count_voices() == 0 and not engine.is_processing(), "without ceremony it just fades out, then rests")
	engine.set_running(true, false)
	check(engine.is_looping() and not engine.is_starting(), "already running (a loaded level): straight to the loop")
	engine.queue_free()

	var hiss := _make_engine()
	hiss.follow_visibility = true
	hiss.visible = false
	remove_child(hiss)
	hiss.request_ready()
	add_child(hiss)
	check(not hiss.running, "following visibility: quiet while hidden")
	hiss.visible = true
	check(hiss.running, "heard when shown")
	hiss.visible = false
	check(not hiss.running, "and quiet again when hidden")
	hiss.queue_free()


func _check_one_shots() -> void:
	await _seconds(0.3)
	var cue := SoundCue.new()
	cue.stream = load("res://assets/audio/placeholder/horn.wav")
	cue.volume_db = -40.0
	cue.max_voices = 2
	cue.min_interval = 0.1
	check(Sounds.play_at(cue, Vector3.ZERO) and not Sounds.play_at(cue, Vector3.ZERO), "not twice within its interval")
	for i in 3:
		await _seconds(0.15)
		Sounds.play_at(cue, Vector3.ZERO)
	check(Sounds.count_playing(cue) == 2, "no more than its voices at once (%d)" % Sounds.count_playing(cue))
	await _seconds(0.15)
	Sounds.hush(0.2)
	check(not Sounds.play_at(cue, Vector3.ZERO), "hushed: nothing plays")
	await _seconds(0.3)
	check(Sounds.play_at(cue, Vector3.ZERO), "and does after")
	check(not Sounds.play(null), "an empty cue is fine")


func _check_volumes() -> void:
	var before := GameSettings.get_value(GameSettings.EFFECTS_VOLUME) as float
	var bus := AudioServer.get_bus_index(&"Effects")
	GameSettings.set_value(GameSettings.EFFECTS_VOLUME, 0.5, false)
	check(absf(AudioServer.get_bus_volume_db(bus) - linear_to_db(0.5)) < 0.01, "a volume setting moves its bus")
	GameSettings.set_value(GameSettings.EFFECTS_VOLUME, 0.0, false)
	check(AudioServer.is_bus_mute(bus), "zero is silent")
	var slider := (load("res://ui/menu/volume_slider.tscn") as PackedScene).instantiate() as VolumeSlider
	slider.setting = GameSettings.EFFECTS_VOLUME
	add_child(slider)
	GameSettings.set_value(GameSettings.EFFECTS_VOLUME, 0.3, false)
	await frames(1)
	check((slider.get_node("Slider") as HSlider).value == 30.0, "its slider shows it")
	slider.queue_free()
	GameSettings.set_value(GameSettings.EFFECTS_VOLUME, before, false)
	check(not AudioServer.is_bus_mute(bus), "and back")


## The yard: what is heard when.
func _check_yard() -> void:
	await load_level()
	check(Sounds.is_hushed(), "a level that sets itself up is hushed")
	var player := get_tree().get_first_node_in_group(Player.GROUP) as Player
	var generator := _find(PowerSource) as PowerSource
	check(generator.running and generator.sound.is_looping() and not generator.sound.is_starting(),
			"the generator is already running when the level starts")
	await _seconds(1.8)
	var click := load("res://data/sounds/switch.tres") as SoundCue
	player.global_position = generator.global_position + Vector3(0, 0, 2)
	await frames(2)
	(generator.get_node("Panel") as Interactable).interacted.emit(player)
	check(not generator.sound.running and Sounds.count_playing(click) == 1, "switched off: it winds down, and the switch clicks")
	(generator.get_node("Panel") as Interactable).interacted.emit(player)
	check(generator.sound.is_starting(), "switched on: it starts up")
	generator.load_state({"running": false}, null)
	generator.load_state({"running": true}, null)
	check(generator.sound.is_looping() and not generator.sound.is_starting(), "loaded running: straight to the loop")

	var sounds := level.find_children("*", "WorldSounds", true, false).front() as WorldSounds
	Wallet.earn(1.0)
	check(Sounds.count_playing(sounds.cash) == 1, "money rings")
	Slag.add(1.0)
	check(Sounds.count_playing(sounds.slag) == 1, "slag ticks")

	# A steel bar dropped on the floor.
	var preset := load("res://data/props/scrap/flat_bar.tres") as VoxelBodyPreset
	var bar := preset.create_body()
	VoxelBodyPreset.add_at(bar, level, Transform3D(Basis.IDENTITY, player.global_position + Vector3(1.5, 2.0, 1.0)))
	sounds.impacts.watch(bar)
	var hits := 0
	for i in 120:
		await frames(1)
		hits = maxi(hits, Sounds.count_playing(sounds.impacts.cue))
	check(hits >= 1, "a dropped bar clangs (%d at once)" % hits)
	await _seconds(MAX_WATCH)
	check(sounds.impacts.count_watched() == 0, "and is forgotten once it lies still")

	# The torch, held on nothing in range and then on a thing.
	var flame := player.torch.get_node("Flame") as MachineSound
	press(InputActions.TORCH, true)
	await frames(4)
	check(flame.running, "the torch burns")
	press(InputActions.TORCH, false)
	await frames(4)
	check(not flame.running, "and goes out")

	var fabricator := _find(Fabricator) as Fabricator
	var hum := fabricator.get_node("Sounds/Hum") as MachineSound
	check(not hum.running, "a wrecked fabricator is silent")
	fabricator.restore_now()
	await frames(4)
	check(hum.running == fabricator.is_lit() and fabricator.is_lit(), "restored, it hums")
	check(Sounds.count_playing((fabricator.get_node("Sounds") as FabricatorSounds).horn) <= 1, "its horn sounds once")
	check((_find(Crucible).get_node("Sounds/Bubbling") as MachineSound).running, "the crucible bubbles")


const MAX_WATCH := ImpactSounds.WATCH_SECONDS


func _make_engine() -> MachineSound:
	var engine := MachineSound.new()
	engine.start_stream = load("res://assets/audio/placeholder/power_up.wav")
	engine.loop_stream = load("res://assets/audio/placeholder/drone_loop.wav")
	engine.stop_stream = load("res://assets/audio/placeholder/door_shut.wav")
	engine.loop_from = 0.5
	engine.start_fade = 0.3
	engine.stop_fade = 0.3
	engine.volume_db = -40.0
	add_child(engine)
	return engine


func _find(type: Script) -> Node:
	return level.find_children("*", type.get_global_name(), true, false).front()


func _seconds(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


## Loudness of what was captured, in windows of 0.1 s (dB).
func _measure() -> PackedFloat32Array:
	var heard := _capture.get_buffer(_capture.get_frames_available())
	var size := int(AudioServer.get_mix_rate() * SECONDS_PER_WINDOW)
	var out := PackedFloat32Array()
	@warning_ignore("integer_division")
	for i in heard.size() / size:
		var sum := 0.0
		for j in range(i * size, (i + 1) * size, 4):
			sum += heard[j].length_squared()
		out.append(linear_to_db(maxf(sqrt(sum / (size / 4.0) * 0.5), 0.00001)))
	return out


static func _lowest(levels: PackedFloat32Array, from: int, to: int) -> float:
	var lowest := INF
	for i in range(from, mini(to, levels.size())):
		lowest = minf(lowest, levels[i])
	return lowest


## Every half second.
static func _describe(levels: PackedFloat32Array) -> String:
	var out := PackedStringArray()
	for i in range(0, levels.size() - 4, 5):
		var sum := 0.0
		for j in 5:
			sum += db_to_linear(levels[i + j]) ** 2
		out.append("%.0f" % linear_to_db(sqrt(sum / 5.0)))
	return " ".join(out)
