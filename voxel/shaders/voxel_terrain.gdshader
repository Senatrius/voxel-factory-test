shader_type spatial;
// Ground of voxel columns (VoxelTerrain). The map picture gives each column its kind and tone;
// the kinds texture says what a kind looks like (row 0: rgb colour, a roughness; row 1: r grain,
// g tone strength, b wetness). Each grain-sized voxel gets its own shade, which fades out with
// distance before it would shimmer.

uniform sampler2D map : filter_nearest, repeat_disable;
uniform sampler2D kinds : filter_nearest, repeat_disable;
uniform vec2 extent;
uniform float cell_size = 0.08;
uniform float grain_size = 0.04;

varying vec3 local_pos;
varying vec3 local_normal;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

vec3 to_linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
}

void fragment() {
	// A hair inside the voxel, so a wall takes the colour of the column it belongs to.
	vec3 inside = local_pos - local_normal * grain_size * 0.5;
	ivec2 column = clamp(ivec2((inside.xz + extent * 0.5) / cell_size), ivec2(0), textureSize(map, 0) - 1);
	vec4 drawn = texelFetch(map, column, 0);
	int kind = int(drawn.r * 255.0 + 0.5);
	vec4 look = texelFetch(kinds, ivec2(kind, 0), 0);
	vec4 more = texelFetch(kinds, ivec2(kind, 1), 0);

	vec3 cell = floor(inside / grain_size);
	float pixel = length(fwidth(local_pos)) / grain_size;
	// Three sizes of grain (1, 2 and 4 voxels), the coarser ones carrying on where the finer fade.
	vec3 seen = clamp(1.8 - pixel * vec3(1.0, 0.5, 0.25), 0.0, 1.0);
	float shade = (hash13(cell) - 0.5) * 0.75 * seen.x + (hash13(floor(cell * 0.5) + 3.0) - 0.5) * 0.8 * seen.y
			+ (hash13(floor(cell * 0.25) + 7.0) - 0.5) * 0.6 * seen.z;
	float tone = 1.0 + (drawn.g * 255.0 - 128.0) / 128.0 * more.g;
	ALBEDO = to_linear(look.rgb) * max(tone * (1.0 + shade * more.r * 2.0), 0.02);
	ROUGHNESS = look.a;
	SPECULAR = mix(0.35, 0.6, more.b);
	METALLIC = 0.0;
}
