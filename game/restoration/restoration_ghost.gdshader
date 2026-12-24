shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;
// What is still missing from a machine being restored: a faint hologram of its surface, brighter
// where it is seen edge-on, with a line sweeping up it. The mesh is in voxel units. Layers
// already built are real voxels and are left out.

instance uniform float built_layers = 0.0;
uniform vec4 tint : source_color = vec4(0.25, 0.72, 1.0, 1.0);
uniform float strength = 0.16;
uniform float scan_speed = 0.35;
// Voxels between sweeping lines.
uniform float scan_spacing = 48.0;

varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
}

void fragment() {
	vec3 cell = floor(local_pos - local_normal * 0.5);
	if (cell.y < built_layers) {
		discard;
	}
	float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	// Every fourth voxel a fine line, faded out where it would shimmer.
	vec3 grid = abs(fract(local_pos / 4.0) - 0.5) * 2.0;
	vec3 along = step(vec3(0.5), abs(local_normal));
	vec3 lines = smoothstep(0.86, 0.95, grid) * (1.0 - along);
	float fade = 1.0 - smoothstep(0.3, 1.0, length(fwidth(local_pos)));
	float line = max(lines.x, max(lines.y, lines.z)) * fade;
	float scan = smoothstep(0.94, 1.0, fract(cell.y / scan_spacing - TIME * scan_speed));
	ALBEDO = tint.rgb * strength * (0.35 + rim + line * 0.9 + scan * 1.6);
}
