shader_type canvas_item;

uniform float floor_height = 0.83;
uniform bool full_length = true;

// Hammered soot and a pool of cool light behind the figure.
float grain(vec2 p) {
	vec3 seed = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	seed += dot(seed, seed.yzx + 33.33);
	return fract((seed.x + seed.y) * seed.z);
}

void fragment() {
	vec2 position = FRAGCOORD.xy;
	float texture_grain = grain(position) + grain(floor(position / 3.0)) * 0.4 - 0.7;
	vec2 subject = (UV - vec2(0.78, 0.44)) * vec2(3.2, 1.5);
	float light = max(0.0, 1.0 - length(subject));
	vec3 studio = mix(vec3(0.06, 0.065, 0.07), vec3(0.33, 0.41, 0.43), light);
	if (full_length) {
		vec2 floor_point = (UV - vec2(0.78, floor_height)) * vec2(6.6, 25.0);
		float radius = dot(floor_point, floor_point);
		studio += vec3(0.076, 0.066, 0.058) * exp(-radius * 0.28);
		studio *= 1.0 - 0.86 * exp(-radius * 2.0);
	}
	vec3 slate = mix(vec3(0.14, 0.105, 0.08), vec3(0.06, 0.05, 0.045), UV.y);
	COLOR = vec4(mix(slate, studio, step(0.56, UV.x)) + texture_grain * 0.031, 1.0);
}
