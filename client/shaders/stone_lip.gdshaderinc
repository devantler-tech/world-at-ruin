instance uniform bool raised_stone = false;
uniform sampler2D bed_heights : filter_nearest, repeat_disable;
varying vec2 lip_profile;

// Match the diagonal in WorldGen.surface_height_at. Sample only upright
// vertices. The height then interpolates along each split side triangle.
float bed_height(vec2 xz) {
	ivec2 cells = textureSize(bed_heights, 0) - ivec2(1);
	vec2 grid = clamp(xz / bed_size + 0.5, 0.0, 1.0) * vec2(cells);
	ivec2 p = min(ivec2(grid), cells - ivec2(1));
	vec2 f = grid - vec2(p);
	ivec2 corner = f.x >= f.y ? ivec2(1, 0) : ivec2(0, 1);
	return (1.0 - max(f.x, f.y)) * texelFetch(bed_heights, p, 0).r
		+ abs(f.x - f.y) * texelFetch(bed_heights, p + corner, 0).r
		+ min(f.x, f.y) * texelFetch(bed_heights, p + ivec2(1), 0).r;
}

// Slab profile and wear use the actual triangle height in both displays.
void stone_wear(float dist, float grain, float hx, float hz, float plate_fw,
		float joint, vec2 toward_other, float adjacent, vec3 base,
		inout vec3 albedo, inout vec3 bump) {
	float close = 1.0 - smoothstep(9.0, 30.0, dist);
	float chips = clamp(0.5 + 1.6 * (grain - hx) + 0.8 * (hz - grain), 0.0, 1.0);
	float wear = close * (1.0 - smoothstep(0.035, 0.14, plate_fw));
	if (lip_profile.y > 0.0) {
		float foot = 1.0 - smoothstep(0.0, 0.045 + 0.06 * grain, lip_profile.x);
		float crown = 1.0 - smoothstep(0.0, 0.045 + 0.24 * chips, 1.0 - lip_profile.y);
		float bank = 1.0 - smoothstep(0.0, 0.045, lip_profile.x - 0.052 * (hz - 0.36));
		albedo = mix(albedo, base * ash_color * 2.0, bank * close * 0.74);
		albedo *= 1.0 - close * (0.28 + 0.54 * foot - crown * 0.32);
		bump.y += close * (crown * (0.36 + chips) - 0.28 * foot);
	} else if (raised_stone) {
		// Interrupted flakes expose a lighter shoulder. Leave joined cells whole.
		float rim = wear * (1.0 - smoothstep(0.0, 0.025 + 0.12 * chips, joint));
		float dust = rim * smoothstep(0.39, 0.65, grain);
		albedo = mix(albedo, base * ash_color * 2.0, dust * 0.78);
		albedo *= 1.0 + rim * (chips - 0.36) * 0.64;
		bump.xz += rim * toward_other * (0.10 + 0.28 * chips);
	} else {
		// A short falloff into exposed ash, only beside a separate stone.
		float shade = 1.0 - smoothstep(0.0, 0.10 + 0.09 * grain, joint);
		albedo *= 1.0 - 0.60 * shade * wear * adjacent;
	}
}
