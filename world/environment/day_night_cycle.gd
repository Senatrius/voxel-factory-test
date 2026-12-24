class_name DayNightCycle
extends Node
## A golden-hour day: the sun never climbs past a low afternoon. Over one cycle it swings from
## MAX_ELEVATION (warm afternoon) through sunset to MIN_ELEVATION below the horizon (night) and
## back up through dawn, going once round the sky. Below the horizon the same light is the
## moon: low on the other side, cool and dim, so night is dark enough for lamps to matter and
## light enough to work in.
##
## Colours and strengths follow the sun's elevation through the gradients and curves below
## (position 0 = MIN_ELEVATION, 1 = MAX_ELEVATION), editable in the inspector; left empty, the
## defaults are used. It works on its own copy of the environment (the saved one stays as it
## is), updates every UPDATE_INTERVAL seconds (the sun moves a few hundredths of a degree in
## between) and lets the sky's reflections update incrementally: re-rendering them in full on
## every change would cost GPU time for a change nobody can see.

## Lamps set to dusk-to-dawn (PowerLamp) find the cycle in this group.
const GROUP := &"day_night_cycle"
const MAX_ELEVATION := 55.0
const MIN_ELEVATION := -35.0
## It counts as dark (dusk-to-dawn lamps on) below this sun elevation (degrees): like a real
## light sensor, a little before the sun is down.
const DARK_ELEVATION := 3.0

## It became dark (dusk) or light (dawn).
signal dark_changed(dark: bool)
const UPDATE_INTERVAL := 0.05

@export var sun: DirectionalLight3D
@export var world_environment: WorldEnvironment
## Minutes of play per cycle.
@export_range(1.0, 120.0) var cycle_minutes := 60.0
## Where in the cycle it is: 0 = afternoon (highest), 0.5 = midnight. Starts in the evening,
## at the sunset the yard was lit with before.
@export_range(0.0, 1.0) var time_of_day := 0.19
@export var running := true
## The sun's compass direction at time 0 (degrees); it turns once round per cycle.
@export var azimuth_offset := 71.5

@export_group("Look")
## Sun (or moon, below the horizon) colour and energy.
@export var light_color: Gradient
@export var light_energy: Curve
@export var sky_top: Gradient
@export var sky_horizon: Gradient
@export var ground_horizon: Gradient
@export var fog_color: Gradient
## Ambient light energy, sky brightness (reflections) and exposure.
@export var ambient_energy: Curve
@export var sky_energy: Curve
@export var exposure: Curve

var _environment: Environment
var _sky: ProceduralSkyMaterial
var _timer := 0.0
var _dark := false


## The cycle in the tree, or null.
static func find(tree: SceneTree) -> DayNightCycle:
	return tree.get_first_node_in_group(GROUP) as DayNightCycle


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group(SaveContext.GROUP)
	_fill_defaults()
	_dark = get_sun_elevation() < DARK_ELEVATION
	if world_environment != null and world_environment.environment != null:
		_environment = world_environment.environment.duplicate(true)
		world_environment.environment = _environment
		if _environment.sky != null:
			_environment.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
			_sky = _environment.sky.sky_material as ProceduralSkyMaterial
	apply()


func _process(delta: float) -> void:
	if running:
		time_of_day = fposmod(time_of_day + delta / (cycle_minutes * 60.0), 1.0)
	_timer -= delta
	if _timer <= 0.0:
		_timer = UPDATE_INTERVAL
		apply()


## The sun's elevation now (degrees; below 0 at night).
func get_sun_elevation() -> float:
	var middle := (MAX_ELEVATION + MIN_ELEVATION) * 0.5
	var swing := (MAX_ELEVATION - MIN_ELEVATION) * 0.5
	return middle + swing * cos(time_of_day * TAU)


## Whether the sun is down.
func is_night() -> bool:
	return get_sun_elevation() < 0.0


## Whether it is dark enough for dusk-to-dawn lamps (see DARK_ELEVATION).
func is_dark() -> bool:
	return _dark


## Sets the light, sky, fog and exposure for time_of_day now.
func apply() -> void:
	var elevation := get_sun_elevation()
	if (elevation < DARK_ELEVATION) != _dark:
		_dark = not _dark
		dark_changed.emit(_dark)
	var at := inverse_lerp(MIN_ELEVATION, MAX_ELEVATION, elevation)
	var azimuth := deg_to_rad(azimuth_offset) + time_of_day * TAU
	if sun != null:
		# Below the horizon the light is the moon, as high on the other side as the sun is low.
		var up := elevation if elevation >= 0.0 else -elevation
		var side := 1.0 if elevation >= 0.0 else -1.0
		var position := Vector3(cos(deg_to_rad(up)) * sin(azimuth) * side, sin(deg_to_rad(up)), cos(deg_to_rad(up)) * cos(azimuth) * side)
		sun.global_basis = Basis.looking_at(-position, Vector3.UP)
		sun.light_color = light_color.sample(at)
		sun.light_energy = light_energy.sample(at)
	if _environment != null:
		_environment.ambient_light_energy = ambient_energy.sample(at)
		_environment.volumetric_fog_albedo = fog_color.sample(at)
		_environment.tonemap_exposure = exposure.sample(at)
	if _sky != null:
		_sky.sky_top_color = sky_top.sample(at)
		_sky.sky_horizon_color = sky_horizon.sample(at)
		_sky.ground_horizon_color = ground_horizon.sample(at)
		_sky.sky_energy_multiplier = sky_energy.sample(at)


## Defaults for whatever look isn't set: keys at -15 (night), -6 (dusk), 0 (horizon), 12 (the
## yard's old sunset) and 25 degrees (afternoon).
func _fill_defaults() -> void:
	var keys := PackedFloat32Array([-15.0, -6.0, 0.0, 12.0, 25.0])
	if light_color == null:
		light_color = _gradient(keys, [Color(0.55, 0.65, 1.0), Color(0.6, 0.68, 1.0), Color(1.0, 0.5, 0.3), Color(1.0, 0.8, 0.6), Color(1.0, 0.88, 0.72)])
	if light_energy == null:
		light_energy = _curve(keys, [0.6, 0.3, 0.0, 2.2, 2.6])
	if sky_top == null:
		sky_top = _gradient(keys, [Color(0.05, 0.08, 0.16), Color(0.08, 0.1, 0.2), Color(0.2, 0.25, 0.42), Color(0.26, 0.37, 0.55), Color(0.32, 0.45, 0.65)])
	if sky_horizon == null:
		sky_horizon = _gradient(keys, [Color(0.1, 0.12, 0.2), Color(0.4, 0.25, 0.3), Color(0.95, 0.45, 0.28), Color(0.93, 0.66, 0.45), Color(0.9, 0.74, 0.56)])
	if ground_horizon == null:
		ground_horizon = _gradient(keys, [Color(0.07, 0.07, 0.09), Color(0.2, 0.15, 0.16), Color(0.6, 0.38, 0.28), Color(0.7, 0.5, 0.36), Color(0.72, 0.56, 0.42)])
	if fog_color == null:
		fog_color = _gradient(keys, [Color(0.35, 0.42, 0.6), Color(0.5, 0.45, 0.55), Color(0.85, 0.55, 0.42), Color(0.95, 0.78, 0.62), Color(0.95, 0.82, 0.68)])
	if ambient_energy == null:
		ambient_energy = _curve(keys, [0.35, 0.38, 0.45, 0.55, 0.65])
	if sky_energy == null:
		sky_energy = _curve(keys, [0.25, 0.4, 0.8, 1.0, 1.0])
	if exposure == null:
		exposure = _curve(keys, [1.5, 1.3, 1.1, 1.05, 1.0])


static func _gradient(keys: PackedFloat32Array, colors: Array[Color]) -> Gradient:
	var out := Gradient.new()
	var offsets := PackedFloat32Array()
	for key in keys:
		offsets.append(inverse_lerp(MIN_ELEVATION, MAX_ELEVATION, key))
	out.offsets = offsets
	out.colors = PackedColorArray(colors)
	return out


static func _curve(keys: PackedFloat32Array, values: Array[float]) -> Curve:
	var out := Curve.new()
	out.min_value = 0.0
	out.max_value = 4.0
	for i in keys.size():
		out.add_point(Vector2(inverse_lerp(MIN_ELEVATION, MAX_ELEVATION, keys[i]), values[i]), 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
	return out


func save_state(_context: SaveContext) -> Dictionary:
	return {"time_of_day": time_of_day}


func load_state(state: Dictionary, _context: SaveContext) -> void:
	time_of_day = state.get("time_of_day", time_of_day)
	apply()
