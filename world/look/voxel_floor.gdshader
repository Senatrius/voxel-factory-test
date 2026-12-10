shader_type spatial;
// Concrete floor in the voxel style: world-space cells the size of a voxel with per-cell shade,
// large stains, and darker wet patches that reflect (pair with screen-space reflections).

uniform vec3 concrete : source_color = vec3(0.42, 0.40, 0.37);
uniform vec3 stain : source_color = vec3(0.22, 0.19, 0.16);
uniform float cell_size = 0.04;
uniform float stain_scale = 0.35;
uniform float wet_amount : hint_range(0.0, 1.0) = 0.35;

varying vec3 world_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * value_noise(p);
		p *= 2.07;
		a *= 0.5;
	}
	return v;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 cell = floor(world_pos.xz / cell_size);
	vec2 snapped = cell * cell_size;
	float shade = hash(cell) * 0.12 - 0.06;
	float dirt = smoothstep(0.45, 0.75, fbm(snapped * stain_scale));
	float wet = smoothstep(1.0 - wet_amount * 0.5, 1.0 - wet_amount * 0.5 + 0.06, fbm(snapped * 0.22 + 13.0));
	vec3 color = mix(concrete, stain, dirt * 0.8) * (1.0 + shade);
	ALBEDO = color * mix(1.0, 0.55, wet);
	ROUGHNESS = mix(0.92, 0.08, wet);
	SPECULAR = mix(0.35, 0.6, wet);
}
