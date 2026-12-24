extends TestCase
## The day-night cycle (DayNightCycle in the yard): the sun swings between a low afternoon and
## below the horizon, never midday; at night the light is a dim, cool moon shining down from the
## other side; the cycle moves on by itself; it changes its own copy of the environment, never
## the saved one.

const ENVIRONMENT := "res://world/environment/factory_environment.tres"


func run() -> void:
	await load_level()
	var cycle := level.get_node("DayNightCycle") as DayNightCycle
	cycle.running = false
	var saved: Environment = load(ENVIRONMENT)
	var saved_exposure := saved.tonemap_exposure

	cycle.time_of_day = 0.0
	cycle.apply()
	var noon_down := (-cycle.sun.global_basis.z).y
	var day_energy := cycle.sun.light_energy
	check(is_equal_approx(cycle.get_sun_elevation(), DayNightCycle.MAX_ELEVATION) and is_equal_approx(noon_down, -sin(deg_to_rad(DayNightCycle.MAX_ELEVATION))),
			"at its highest the sun is %.0f degrees up, no higher" % cycle.get_sun_elevation())

	cycle.time_of_day = 0.5
	cycle.apply()
	var moon := cycle.sun
	var moon_down := (-moon.global_basis.z).y
	note("night: light energy %.2f (day %.2f), colour %s" % [moon.light_energy, day_energy, moon.light_color])
	check(cycle.is_night() and moon_down < -0.2 and moon.light_energy < day_energy * 0.5 and moon.light_color.b > moon.light_color.r,
			"at midnight the light is the moon: shining down, dim and cool")

	var env := (level.get_node("WorldEnvironment") as WorldEnvironment).environment
	check(env != saved and is_equal_approx(saved.tonemap_exposure, saved_exposure) and not is_equal_approx(env.tonemap_exposure, saved_exposure),
			"it changes its own copy of the environment, not the saved one")
	check(env.sky.process_mode == Sky.PROCESS_MODE_INCREMENTAL, "the sky's reflections update incrementally")

	cycle.cycle_minutes = 1.0
	cycle.running = true
	var before := cycle.time_of_day
	await frames(60)
	var moved := fposmod(cycle.time_of_day - before, 1.0)
	check(moved > 0.01 and moved < 0.03, "it moves on by itself (%.3f of a 1-minute cycle in a second)" % moved)
