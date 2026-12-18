shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;
// The ghost of a blueprint on the fabricator's plate (a MultiMesh, one instance per voxel in
// build order): faint glowing cubes with brighter edges and a slow scan line. Instances below
// built_count are already real voxels and aren't drawn.

instance uniform int built_count = 0;
uniform vec4 tint : source_color = vec4(0.25, 0.72, 1.0, 1.0);
uniform float strength = 0.22;
uniform float edge_boost = 1.6;
uniform float scan_speed = 0.12;

varying float hidden;
varying vec3 local;
varying vec3 world;
varying float half_size;

void vertex() {
	hidden = INSTANCE_ID < built_count ? 1.0 : 0.0;
	local = VERTEX;
	half_size = max(max(abs(VERTEX.x), abs(VERTEX.y)), abs(VERTEX.z));
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (hidden > 0.5) {
		discard;
	}
	vec3 d = vec3(half_size) - abs(local);
	float w = half_size * 0.22;
	float near_edges = step(d.x, w) + step(d.y, w) + step(d.z, w);
	float edge = step(2.0, near_edges);
	float scan = smoothstep(0.92, 1.0, fract(world.y * 8.0 - TIME * scan_speed * 8.0));
	ALBEDO = tint.rgb * strength * (0.35 + edge * edge_boost + scan * 0.8);
}
