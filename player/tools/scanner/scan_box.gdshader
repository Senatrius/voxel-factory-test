shader_type spatial;
// Scanner overlay boxes (parts inside things): seen through whatever is in front, tinted per
// box.
render_mode unshaded, blend_add, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;

uniform float strength = 1.0;
instance uniform vec3 tint = vec3(0.3, 1.0, 0.5);

void fragment() {
	ALBEDO = tint * strength;
}
