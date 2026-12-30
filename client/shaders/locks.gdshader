shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx;

uniform vec3 cut_0 : source_color;
uniform vec3 cut_1 : source_color;
uniform vec3 cut_2 : source_color;
uniform vec3 cut_3 : source_color;
uniform sampler2D iris : source_color, filter_linear_mipmap, repeat_disable;

instance uniform vec3 eye_pose : instance_index(6) = vec3(0.0);
instance uniform vec3 eyelid_tone : instance_index(7) = vec3(0.74, 0.49, 0.35);

// In the eye chart +x is towards the ear and +y is down. The advancing
// upper edge meets the lower one on a shallow arc below the centreline.
vec2 edges(float x) {
	float arc = clamp(1.0 - x * x * 1.21, 0.0, 1.0);
	float corner = -0.046 - 0.085 * x;
	float seam = corner + 0.161 * arc;
	return mix(corner + vec2(-0.405, 0.342) * arc, vec2(seam), eye_pose.z);
}

// One width of strand, gone before it is finer than two pixels.
float strand(float phase) {
	return sin(phase) * (1.0 - smoothstep(1.1, 2.6, fwidth(phase)));
}

// Broad locks for the simple cut in the world, from -1 to 1. Around the
// head u runs over 4 pi, so every half number closes without a seam.
float broad(float u, float t, float curl) {
	float s = u + 0.55 * t;
	float locks = 0.40 * strand(s * 7.5 + 1.9 * sin(s * 2.5)) + 0.34 * strand(s * 17.0 + 2.2 * sin(s * 3.5 + 1.0));
	locks += 0.26 * strand(s * 38.0 + 1.6 * sin(s * 5.5));
	float curls = strand(u * 8.0 + 1.7 * sin(t * 15.0)) * strand(t * 24.0 + 1.5 * sin(u * 5.0));
	return mix(locks, curls, curl);
}

void vertex() {
	if (UV2.y < 1.5 && eye_pose.z > 0.0) {
		vec2 lid = edges((UV.x * 2.0 - 1.0) * UV2.y);
		float y = UV.y * 2.0 - 1.0;
		float cover = smoothstep(-0.10, 0.045, max(lid.x - y, y - lid.y));
		// Move the covered surface out over the cornea, never the head.
		VERTEX += NORMAL * (cover * 0.00102 * smoothstep(0.0, 0.3, eye_pose.z));
	}
}

void fragment() {
	if (UV2.y > 1.5) {
		vec3 tint = UV2.x < 0.5 ? cut_0 : (UV2.x < 1.5 ? cut_1 : (UV2.x < 2.5 ? cut_2 : cut_3));
		float curl = UV2.x == 1.0 ? 1.0 : 0.0;
		float t = UV.y;
		float phase = COLOR.g * 6.28;
		float u = UV.x + sin(t * 4.0 + phase) * 0.025 + curl * 0.12 * sin(phase + t * 11.0);
		float detail = 1.0 - smoothstep(0.014, 0.073, fwidth(u));
		float thread = sin(u * 109.0 + phase) * 0.17 + cos(u * 232.0 + 0.5 * sin(u * 42.0)) * 0.13;
		float band = 0.77 + 0.12 * cos(39.0 * u + phase) + 0.05 * sin(u * 80.0);
		float fibre = mix(0.81, band + thread, detail);
		float light = mix(0.47, 1.60, COLOR.r) * (0.62 + 0.56 * smoothstep(0.0, 0.6, t));
		light *= 1.0 + COLOR.b * 0.62 * broad(UV.x, t, curl);
		ALBEDO = tint * light * fibre;
		ROUGHNESS = clamp(0.69 - fibre * 0.15, 0.31, 0.72);
		SPECULAR = 0.06 + 0.11 * fibre;
	} else {
		ALBEDO = texture(iris, UV - eye_pose.xy * 0.5).rgb;
		ROUGHNESS = 0.28;
		SPECULAR = 0.72;
		if (eye_pose.z > 0.0) {
			vec2 p = (UV * 2.0 - 1.0) * vec2(UV2.y, 1.0);
			vec2 lid = edges(p.x);
			float upper = lid.x - p.y;
			float lower = p.y - lid.y;
			float edge = max(upper, lower);
			float aa = clamp(0.55 * fwidth(p.y), 0.005, 0.045);
			if (edge > -aa || eye_pose.z > 0.95) {
				// Fade the lid into the shade under the brow. The shadow
				// stays at the socket while a single lash follows the lid.
				float arc = clamp(1.0 - 1.21 * p.x * p.x, 0.0, 1.0);
				float root = p.y + 0.046 + 0.085 * p.x + 0.24 * arc;
				float shadow = mix(0.68, 0.51, smoothstep(0.24, 0.43, eyelid_tone.g));
				float shade = shadow * (1.0 - smoothstep(-0.005, 0.30, root));
				shade += 0.12 * p.x * p.x + 0.25 * smoothstep(0.02, 0.28, lower);
				float lash = (1.0 - smoothstep(0.003, 0.048 + aa, abs(upper))) * arc;
				vec3 pigment = OUTPUT_IS_SRGB ? eyelid_tone : pow(eyelid_tone, vec3(2.2));
				vec3 skin = pigment * vec3(0.91, 0.764, 0.713) * (1.0 - shade) * (1.0 - 0.74 * lash);
				float cover = smoothstep(-aa, aa, edge);
				cover = mix(cover, 1.0, smoothstep(0.95, 1.0, eye_pose.z));
				ALBEDO = mix(ALBEDO, skin, cover);
				ROUGHNESS = mix(ROUGHNESS, 0.73, cover);
				SPECULAR = mix(SPECULAR, 0.22, cover);
			}
		}
	}
}
