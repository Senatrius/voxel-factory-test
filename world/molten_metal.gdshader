shader_type spatial;
// Surface of the molten pool: bright, slowly churning, with darker crust drifting on top.

uniform vec3 hot_color : source_color = vec3(1.0, 0.42, 0.08);
uniform vec3 crust_color : source_color = vec3(0.35, 0.08, 0.02);
uniform float energy = 1.8;
uniform float scale = 6.0;
uniform float flow_speed = 0.06;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * value_noise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 p = UV * scale;
	float t = TIME * flow_speed;
	float churn = fbm(p + vec2(t, -t * 0.7) + fbm(p * 0.5 - t) * 1.5);
	float crust = smoothstep(0.52, 0.7, churn);
	vec3 color = mix(hot_color, crust_color, crust);
	ALBEDO = color * 0.2;
	ROUGHNESS = mix(0.25, 0.9, crust);
	EMISSION = mix(hot_color * energy * (0.8 + churn * 0.4), crust_color * 0.6, crust);
}
