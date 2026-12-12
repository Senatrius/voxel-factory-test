shader_type spatial;
// Scanner overlay lines (cables): faint glowing lines seen through walls and floors, with
// pulses running along them in the direction power flows. UV.x is the distance along the
// cable (meters) from its first end.
render_mode unshaded, blend_add, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 live_color : source_color = vec3(0.25, 0.6, 1.0);
uniform vec3 dead_color : source_color = vec3(0.32, 0.36, 0.45);
// Glow of a line between pulses, live and dead.
uniform float live_glow = 0.35;
uniform float dead_glow = 0.18;
uniform float pulse_glow = 1.6;
// Meters between pulses, their speed (m/s) and length (share of the spacing).
uniform float pulse_spacing = 0.7;
uniform float pulse_speed = 1.4;
uniform float pulse_length : hint_range(0.05, 1.0) = 0.3;
// Per line: 1 = power flows towards growing UV.x, -1 the other way, 0 = no power.
instance uniform float flow = 0.0;

void fragment() {
	float live = abs(flow);
	// Coordinate along the flow, so the bright head of each pulse leads.
	float along = UV.x * (flow < 0.0 ? -1.0 : 1.0);
	float phase = fract((along - TIME * pulse_speed) / pulse_spacing);
	float pulse = smoothstep(1.0 - pulse_length, 1.0, phase) * live;
	vec3 color = mix(dead_color, live_color, live);
	ALBEDO = color * (mix(dead_glow, live_glow, live) + pulse * pulse_glow);
}
