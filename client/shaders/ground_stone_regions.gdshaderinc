uniform bool region_stone_enabled = false;
uniform vec3 stone_region_sites[9];
uniform vec2 stone_region_profiles[4];
uniform float stone_region_blend_band = 9.0;

// A site's weight falls with distance, so only the closest site in each
// region can supply its weight. Keep the four distances in profile order.
vec2 regional_stone_thresholds(vec2 at) {
	vec4 closest = vec4(1e20);
	for (int i = 0; i < 9; i++) {
		vec3 site = stone_region_sites[i];
		float d = distance(at, site.xy);
		int region = int(site.z);
		closest = min(closest, vec4(
			region == 0 ? d : 1e20, region == 1 ? d : 1e20,
			region == 2 ? d : 1e20, region == 3 ? d : 1e20));
	}
	float nearest = min(min(closest.x, closest.y), min(closest.z, closest.w));
	vec4 weights = max(vec4(0.0), vec4(1.0) - (closest - vec4(nearest)) / stone_region_blend_band);
	vec2 profile = vec2(0.0);
	float total = 0.0;
	for (int r = 0; r < 4; r++) {
		profile += stone_region_profiles[r] * weights[r];
		total += weights[r];
	}
	return profile / total;
}
