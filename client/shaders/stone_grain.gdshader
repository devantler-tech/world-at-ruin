shader_type canvas_item;
render_mode unshaded, blend_disabled;

// One small repeating patch of the ground's value noise. Round each
// octave's period to whole cells, wrapping the four corners independently.
#include "res://shaders/terrain_surface.gdshaderinc"

float octave(vec2 uv, vec2 period) {
	vec2 p = uv * period;
	vec2 a = mod(floor(p), period);
	vec2 b = mod(a + 1.0, period);
	vec2 u = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(
		mix(terrain_hash3(vec3(a.x, 0.0, a.y)), terrain_hash3(vec3(b.x, 0.0, a.y)), u.x),
		mix(terrain_hash3(vec3(a.x, 0.0, b.y)), terrain_hash3(vec3(b.x, 0.0, b.y)), u.x), u.y);
}

float grain(vec2 uv) {
	return 0.5 * octave(uv, vec2(68.0, 34.0))
		+ 0.25 * octave(uv, vec2(138.0, 69.0))
		+ 0.125 * octave(uv, vec2(280.0, 140.0));
}

void fragment() {
	vec2 e = 0.22 * 6.2 / vec2(68.0, 34.0);
	COLOR = vec4(grain(UV), grain(UV + vec2(e.x, 0.0)), grain(UV + vec2(0.0, e.y)), 1.0);
}
