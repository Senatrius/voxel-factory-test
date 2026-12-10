shader_type spatial;
// Vertices arrive in voxel units (the MeshInstance is scaled by voxel_size), so each voxel
// cell can be found in the fragment shader even after greedy meshing merged faces.

uniform float cell_noise : hint_range(0.0, 0.5) = 0.08;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.75;
uniform float metallic_value : hint_range(0.0, 1.0) = 0.25;

varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
}

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

vec3 srgb_to_linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void fragment() {
	vec3 cell = floor(local_pos - local_normal * 0.5);
	float n = hash13(cell) - 0.5;
	ALBEDO = srgb_to_linear(COLOR.rgb) * (1.0 + n * cell_noise * 2.0);
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value;
}
