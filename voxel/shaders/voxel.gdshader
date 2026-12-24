shader_type spatial;
// Vertices arrive in voxel units (the MeshInstance is scaled by voxel_size), so each voxel
// cell can be found in the fragment shader even after greedy meshing merged faces.
//
// Colours come from textures (see VoxelColors): the voxel behind the pixel gives a palette
// index, the palette its colour. Meshes merge faces by shape alone, so one quad can cover many
// differently coloured voxels. CUSTOM0 carries each quad's centre: samples are pulled a hair
// towards it, so pixels on a quad's very edge (quads overlap their neighbours slightly to close
// hairline gaps) still read the quad's own voxel, never the empty one beyond.
//
// Hot chunks get their own material with a heat texture: one texel per voxel holding
// (heat when last heated, time when last heated). Heat decays as h0 * exp(-cooling_rate * dt),
// the same formula VoxelHeatField uses, so the glow fades without CPU work.

global uniform float voxel_time;

uniform float cell_noise : hint_range(0.0, 0.5) = 0.05;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.75;
uniform float metallic_value : hint_range(0.0, 1.0) = 0.25;

uniform sampler3D voxel_colors : filter_nearest;
// rgb: colour; a: light the voxel gives off, as a fraction of palette_glow.
uniform sampler2D palette : filter_nearest, source_color;
uniform float palette_glow = 0.0;
// Where this body's grid starts in the colour texture (pieces share their source's texture).
uniform ivec3 color_offset;

uniform bool has_heat = false;
uniform sampler2D heat_tex : filter_nearest;
uniform vec3 chunk_origin;
uniform float cooling_rate = 0.35;
// Temperature at heat 1.0 (melting), in kelvin.
uniform float melt_temperature = 1800.0;
uniform float glow_energy = 12.0;

varying vec3 local_pos;
varying vec3 local_normal;
varying vec3 quad_center;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	quad_center = CUSTOM0.xyz;
}

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

vec3 srgb_to_linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

// Approximate colour of a black body at temperature t (kelvin), after Tanner Helland's fit.
vec3 blackbody(float t) {
	float k = t / 100.0;
	vec3 c;
	if (k <= 66.0) {
		c.r = 1.0;
		c.g = clamp(0.39008157 * log(k) - 0.63184144, 0.0, 1.0);
	} else {
		c.r = clamp(1.29293619 * pow(k - 60.0, -0.1332047592), 0.0, 1.0);
		c.g = clamp(1.12989086 * pow(k - 60.0, -0.0755148492), 0.0, 1.0);
	}
	if (k >= 66.0) {
		c.b = 1.0;
	} else if (k <= 19.0) {
		c.b = 0.0;
	} else {
		c.b = clamp(0.54320679 * log(k - 10.0) - 1.19625409, 0.0, 1.0);
	}
	return srgb_to_linear(c);
}

void fragment() {
	vec3 inside = local_pos - local_normal * 0.5;
	vec3 toward = quad_center - local_normal * 0.5 - inside;
	inside += sign(toward) * min(abs(toward), vec3(0.01));
	vec3 cell = floor(inside);
	int index = int(texelFetch(voxel_colors, ivec3(cell) + color_offset, 0).r * 255.0 + 0.5);
	float n = hash13(cell) - 0.5;
	vec4 painted = texelFetch(palette, ivec2(index, 0), 0);
	vec3 albedo = painted.rgb * (1.0 + n * cell_noise * 2.0);
	EMISSION = painted.rgb * painted.a * palette_glow;

	if (has_heat) {
		ivec3 lc = clamp(ivec3(cell - chunk_origin), ivec3(0), ivec3(15));
		vec2 state = texelFetch(heat_tex, ivec2(lc.x, lc.y + lc.z * 16), 0).rg;
		float h = clamp(state.x * exp(-cooling_rate * max(voxel_time - state.y, 0.0)), 0.0, 1.0);
		// Curved so partly heated metal around a cut already glows orange, as it does for real.
		float temperature = mix(300.0, melt_temperature, pow(h, 0.6));
		// Steel starts to glow visibly around 750-800 K; radiance grows with T^4.
		float visible = smoothstep(750.0, 1050.0, temperature);
		float radiance = pow(temperature / melt_temperature, 4.0);
		EMISSION += blackbody(temperature) * radiance * visible * glow_energy;
		// Heat tint: hot metal darkens as it oxidises.
		albedo *= mix(1.0, 0.45, smoothstep(0.1, 0.6, h));
	}

	ALBEDO = albedo;
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value;
}
