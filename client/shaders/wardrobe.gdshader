shader_type canvas_item;
render_mode unshaded, blend_disabled;

// A ruined causeway disappearing into the ash. Painted once into the
// portrait's backing plate. The horizon stays still while the camera moves.
float grit(vec2 p) {
	vec3 seed = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	seed += dot(seed, seed.yzx + 33.33);
	return fract((seed.x + seed.y) * seed.z);
}

float dust(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(grit(i), grit(i + vec2(1, 0)), f.x),
		mix(grit(i + vec2(0, 1)), grit(i + 1.0), f.x), f.y);
}

float smoke(vec2 p) {
	return dust(p) * 0.49 + dust(p * 2.4) * 0.29 + dust(p * 6.7) * 0.15 + dust(p * 25.0) * 0.07;
}

// Spans have lost their crowns at different heights. Keep the piers
// irregular and give each a narrow sunward face.
float causeway(vec2 p, float wear) {
	float bay = floor(p.x);
	float x = abs(fract(p.x) - 0.5);
	float y = p.y + wear * 0.15;
	float spring = length(vec2(x, min(y, 0.0)));
	float wall = step(0.39, spring);
	float top = mix(-0.49, 0.68, step(0.63, grit(vec2(bay, 7.0))));
	float stones = step(top, y) * wall;
	float buttress = step(0.44 - 0.035 * step(0.27, y), x);
	float tower = buttress * step(-0.72 + grit(vec2(floor(p.x + 0.5), 1.0)) * 0.8, y);
	return max(stones, tower);
}

void fragment() {
	vec2 p = UV;
	float grain = grit(FRAGCOORD.xy) - 0.5;
	float haze = smoke(p * vec2(4.0, 6.5));
	float chip = dust(p * 116.0) - 0.5 + grain * 0.3;
	float beam = dust(vec2(12.0 * p.x + 6.5 * p.y, 0.0));
	float light = 1.0 - smoothstep(0.0, 0.84, length(p - vec2(0.54, 0.42)));
	vec3 sky = mix(vec3(0.09, 0.16, 0.20), vec3(0.56, 0.72, 0.72),
		light * (0.32 + haze + 0.28 * beam));
	float fire = max(0.0, 1.0 - length((p - vec2(0.12, 0.54)) * vec2(1.36, 2.3)));
	vec3 amber = vec3(1.0, 0.58, 0.24);
	sky = mix(sky, amber, fire * (0.6 + haze));
	float side = abs(p.x - 0.52);
	vec3 col = sky;
	for (int i = 0; i < 3; i++) {
		float k = float(i);
		float ridge = smoke(vec2(5.5 * p.x + k * 11.7, k * 3.2));
		float edge = 0.73 + 0.11 * k - side * 0.55 - ridge * 0.23 + chip * 0.016;
		col = mix(col, vec3(0.08, 0.12, 0.16), step(edge, p.y) * (0.30 + k * 0.12));
	}
	vec2 span = vec2(p.x * 6.7 + 0.31, (p.y - 0.41 - p.x * 0.16) * 6.0);
	col = mix(col, vec3(0.13, 0.14, 0.16), 0.71 * causeway(span, chip) * (1.0 - smoothstep(0.49, 0.73, p.y)));
	col += (amber * fire + vec3(0.26, 0.44, 0.48)) * haze * smoothstep(0.47, 0.67, p.y) * 0.69;
	// Two torn cliff faces frame the breach. A streak of reflected light
	// follows the exposed edges, undercut by a much darker fracture.
	float fault = smoke(vec2(p.x * 6.5 + p.y * 1.5, p.y * 2.2));
	float rock = max(p.x - 0.13, 0.87 - p.x) + 0.19 * fault + 0.11 * p.y + chip * 0.015;
	float ledge = 0.93 - 0.4 * side + 0.15 * (fault - 0.5) + 0.023 * chip;
	float face = max(rock - 1.0, p.y - ledge);
	vec3 cliff = vec3(0.042, 0.048, 0.062) + vec3(0.16, 0.15, 0.14) * fault * fault;
	cliff += (0.13 + fire) * amber * (1.0 - smoothstep(0.0, 0.014, face));
	col = mix(col, cliff, step(0.0, face));
	float earth = smoke(vec2(p.x * 6.0, p.y * 110.0));
	col = mix(col, vec3(0.19, 0.16, 0.14) * (0.35 + earth),
		smoothstep(0.79, 0.87, p.y + earth * 0.04));
	col *= 1.0 - 0.68 * smoothstep(0.36, 0.74, length((p - 0.5) * vec2(1.22, 1.0)));
	col += grain * 0.045;
	COLOR = vec4(col, 1.0);
}
