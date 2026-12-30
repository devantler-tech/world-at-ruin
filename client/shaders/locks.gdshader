shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx;

uniform vec3 cut_0 : source_color;
uniform vec3 cut_1 : source_color;
uniform vec3 cut_2 : source_color;
uniform vec3 cut_3 : source_color;
uniform sampler2D iris : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D lashes : filter_linear_mipmap, repeat_disable;

instance uniform vec3 eye_pose : instance_index(6) = vec3(0.0);
instance uniform vec3 eyelid_tone : instance_index(7) = vec3(0.74, 0.49, 0.35);

// +x points to the ear, +y down. Map the kit opening to [-1, 1]. Its
// corners lie at -0.589 and +0.725 radii before the surface moves out.
float span(float x) {
	return (x - 0.068) / 0.657;
}

vec2 edges(float x) {
	float u = span(x);
	float arc = max(0.0, 1.0 - u * u);
	float corner = -0.019 - 0.078 * x;
	float seam = corner + 0.080 * arc;
	return mix(corner + vec2(-0.218 * arc, 0.19 * sqrt(arc)), vec2(seam), eye_pose.z);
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
	if (UV2.y < 1.5) {
		float x = (UV.x * 2.0 - 1.0) * UV2.y;
		float y = UV.y * 2.0 - 1.0;
		vec2 lid = edges(x);
		float cover = smoothstep(-0.10, 0.045, max(lid.x - y, y - lid.y));
		// Seat the front of the sphere in the socket even at rest. The
		// corners stay in contact while the centre rises over the iris.
		float tip = smoothstep(0.24, 0.94, abs(span(x)));
		float lift = mix(0.00333 + 0.00042 * cover * eye_pose.z, x < 0.0 ? 0.00272 : 0.00082, tip);
		lift *= smoothstep(-0.56, -0.31, y) * (1.0 - smoothstep(0.015, 0.36, y));
		lift *= smoothstep(0.46, 0.71, UV2.x);
		VERTEX += NORMAL * lift;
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
		vec2 p = (UV * 2.0 - 1.0) * vec2(UV2.y, 1.0);
		vec2 lid = edges(p.x);
		float u = span(p.x);
		float below_lid = p.y - lid.x;
		float lower = p.y - lid.y;
		float aa = clamp(0.55 * fwidth(p.y), 0.005, 0.045);
		float cover = smoothstep(-aa, aa, max(-below_lid, lower));
		cover = mix(cover, 1.0, max(smoothstep(0.92, 1.0, abs(u)), smoothstep(0.95, 1.0, eye_pose.z)));
		float arc = clamp(1.0 - 1.21 * p.x * p.x, 0.0, 1.0);
		float root = p.y + 0.046 + 0.085 * p.x + 0.24 * arc;
		float shadow = mix(0.68, 0.51, smoothstep(0.24, 0.43, eyelid_tone.g));
		float shade = shadow * (1.0 - smoothstep(-0.005, 0.30, root));
		shade += 0.12 * p.x * p.x + 0.32 * smoothstep(0.01, 0.24, lower);
		float corner_blend = smoothstep(0.83, 1.04, abs(u));
		vec3 skin = eyelid_tone * vec3(0.91, 0.764, 0.713) * (1.0 - shade);
		skin = mix(skin, eyelid_tone * vec3(0.69, 0.52, 0.54), corner_blend);
		// Fibre roots follow the underside of the upper lid, never the iris.
		float reach = mix(0.227, 0.205, eye_pose.z);
		float bundle = texture(lashes, vec2(u * 0.5 + 0.5, below_lid / reach)).r;
		float root_line = 1.0 - smoothstep(0.004, 0.026 + aa, abs(below_lid));
		float fringe = bundle * smoothstep(-aa, aa, below_lid);
		float lash = max(root_line * 0.87, min(1.0, fringe * mix(1.52, 0.94, eye_pose.z))) * (1.0 - corner_blend);
		// Compensate for the larger projected cap. Tighten the highlight
		// only on the wet surface between the lids.
		vec3 iris_color = texture(iris, (UV - 0.5) * 1.23 + 0.5 - eye_pose.xy * 0.5).rgb;
		iris_color *= 1.0 + 0.18 * smoothstep(0.0, 0.21, -p.y);
		NORMAL = normalize(NORMAL - VIEW * (0.42 * (1.0 - cover)));
		ALBEDO = mix(iris_color, OUTPUT_IS_SRGB ? skin : pow(skin, vec3(2.2)), cover);
		vec3 hair = vec3(0.059, 0.035, 0.027);
		ALBEDO = mix(ALBEDO, OUTPUT_IS_SRGB ? hair : pow(hair, vec3(2.2)), lash);
		ROUGHNESS = mix(0.28, 0.73, max(cover, lash));
		SPECULAR = mix(0.72, 0.16, max(cover, lash));
	}
}
