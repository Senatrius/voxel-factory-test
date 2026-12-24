shader_type spatial;
// The face of a WorldScreen: dark glass that reflects its surroundings, with the content glowing
// through it. Faint scanlines (faded out where they would shimmer), darker corners, a slight
// flicker, and a CRT-style power on/off: the picture opens from a bright line and collapses
// back into one.

uniform sampler2D content : source_color, filter_linear, repeat_disable;
// Pixel size of the content, for the scanline spacing.
uniform vec2 resolution = vec2(800.0, 600.0);
// 0 = off, 1 = on; WorldScreen animates it when power changes.
uniform float power : hint_range(0.0, 1.0) = 1.0;
// Emission strength of the content.
uniform float brightness = 1.4;
// Darkening between lines (0 = none), one line every scanline_pixels of content.
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.25;
uniform float scanline_pixels = 3.0;
uniform float vignette : hint_range(0.0, 1.0) = 0.3;
// Brightness wobble over time (fraction).
uniform float flicker : hint_range(0.0, 0.1) = 0.012;
// Shows the content in shades of one colour, by its brightest channel.
uniform bool monochrome = false;
uniform vec3 phosphor : source_color = vec3(1.0);
uniform vec3 glass_color : source_color = vec3(0.02, 0.024, 0.022);
uniform float glass_roughness : hint_range(0.0, 1.0) = 0.12;

void fragment() {
	vec2 centered = UV - 0.5;
	// Power: a line grows sideways first, then opens upwards and downwards.
	float width = smoothstep(0.0, 0.3, power);
	float height = smoothstep(0.3, 1.0, power);
	float half_height = max(height * 0.5, 1.5 / resolution.y);
	float inside = step(abs(centered.x), width * 0.5) * step(abs(centered.y), half_height);
	vec2 source_uv = vec2(UV.x, 0.5 + centered.y / max(height, 0.001));
	vec3 picture = texture(content, source_uv).rgb;
	vec3 flash = vec3(1.0, 0.94, 0.82);
	if (monochrome) {
		picture = max(picture.r, max(picture.g, picture.b)) * phosphor;
		flash = mix(phosphor, vec3(1.0), 0.5);
	}
	vec3 color = mix(flash, picture, height) * inside;

	// Scanlines, faded out once a line period covers less than ~3 screen pixels.
	float lines = UV.y * resolution.y / scanline_pixels;
	float period_on_screen = 1.0 / max(fwidth(lines), 1e-4);
	float scan_fade = smoothstep(2.0, 4.0, period_on_screen);
	float scan = 1.0 - scanline_strength * scan_fade * (0.5 + 0.5 * cos(lines * TAU));

	float corner = 1.0 - vignette * pow(clamp(length(centered * vec2(1.0, 1.25)) * 1.35, 0.0, 1.0), 3.0);
	float wobble = 1.0 + flicker * (fract(sin(floor(TIME * 24.0) * 12.9898) * 43758.5453) - 0.5) * 2.0;

	ALBEDO = glass_color;
	ROUGHNESS = glass_roughness;
	METALLIC = 0.0;
	SPECULAR = 0.5;
	EMISSION = color * scan * corner * wobble * brightness;
}
