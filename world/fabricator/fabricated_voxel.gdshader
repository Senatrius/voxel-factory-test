shader_type spatial;
// Voxels the fabricator has built (a MultiMesh, one instance per voxel): the instance colour is
// the voxel's colour (sRGB, from the model palette); custom data .r is when it was built. New
// voxels glow white-hot and cool through orange and red to their colour over cool_seconds.

instance uniform float now = 0.0;
instance uniform float cool_seconds = 1.5;
uniform float metallic_amount : hint_range(0.0, 1.0) = 0.6;
uniform float roughness_amount : hint_range(0.0, 1.0) = 0.42;
uniform float glow_strength = 6.0;

varying vec3 base_color;
varying float heat;

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void vertex() {
	base_color = srgb_to_linear(COLOR.rgb);
	float age = max(now - INSTANCE_CUSTOM.r, 0.0);
	heat = exp(-3.0 * age / max(cool_seconds, 0.01));
}

void fragment() {
	// Black body, roughly: dull red, then orange, then yellow-white at the hottest.
	vec3 glow = mix(vec3(0.9, 0.12, 0.02), vec3(1.0, 0.45, 0.08), smoothstep(0.2, 0.55, heat));
	glow = mix(glow, vec3(1.0, 0.88, 0.65), smoothstep(0.6, 0.95, heat));
	ALBEDO = mix(base_color, vec3(0.05), heat * 0.85);
	METALLIC = metallic_amount;
	ROUGHNESS = roughness_amount;
	EMISSION = glow * glow_strength * heat * heat;
}
