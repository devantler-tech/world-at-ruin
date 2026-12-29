// The kit's UVs keep the wear on the same spot through shaping and skinning.
shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/noise.gdshaderinc"

// CharacterFactory.WORN_SURFACES
uniform int piece : hint_enum("Drake helm", "Relic goggles", "Ashen bindings");

float band(float distance_to_line, float width, float feather) {
	return 1.0 - smoothstep(width, width + feather, abs(distance_to_line));
}

void fragment() {
	vec2 uv = UV;
	float pixel = clamp(length(fwidth(uv)), 0.0001, 0.012);
	float patches = fbm(vec3(uv * 34.0, 3.0));
	float grain = value_noise(vec3(uv * 690.0, 5.0)) - 0.5;
	grain *= 1.0 - smoothstep(0.0007, 0.003, pixel);
	float worn = smoothstep(0.19, 0.76, patches + 0.12 * grain);
	vec3 brass = mix(vec3(0.105, 0.042, 0.015), vec3(0.54, 0.29, 0.085), worn);
	float relief = 0.0;
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	if (piece == 0) {
		// Dark forged scales with rubbed lower lips, framed by a brass spine.
		vec2 p = vec2(abs(uv.x - 0.5), uv.y);
		float spine = p.x - 0.019 - 0.009 * cos((p.y - 0.51) * 55.0);
		float trim = band(spine, 0.0025, pixel);
		float border = band(spine, 0.0065, pixel);
		vec2 cell = vec2(uv.x * 32.0, uv.y * 42.0);
		cell.x += 0.5 * mod(floor(cell.y), 2.0);
		float lip = 0.88 - fract(cell.y) - 1.38 * pow(abs(fract(cell.x) - 0.5), 2.0);
		float scales = smoothstep(0.004, 0.016, spine) * (1.0 - smoothstep(0.003, 0.010, pixel));
		float groove = band(lip, 0.025, pixel * 42.0) * scales;
		float rub = band(lip - 0.085, 0.02, 0.075) * scales;
		float polish = smoothstep(0.4, 0.93, worn + 0.38 * rub);
		vec3 iron = mix(vec3(0.031, 0.039, 0.051), vec3(0.16, 0.18, 0.19), worn);
		iron = mix(iron, vec3(0.19, 0.062, 0.025), smoothstep(0.82, 0.98, worn));
		iron *= 1.0 - 0.65 * groove + 1.1 * rub * worn - 0.7 * border;
		ALBEDO = mix(iron, brass, trim);
		METALLIC = 0.55 + 0.24 * polish;
		ROUGHNESS = 0.63 - 0.25 * polish + 0.09 * grain;
		relief = (grain * 0.055 + trim * 0.38 - groove * 0.17 + rub * 0.15) * 0.001;
	} else if (piece == 1) {
		// Taper both lenses into the nose bridge. A gasket separates glass and metal.
		vec2 p = vec2(abs(uv.x - 0.5), uv.y - 0.451);
		vec2 q = vec2((p.x - 0.065) / 0.045, p.y / (0.008 + 0.27 * p.x));
		float rim = length(q * q) - 1.0;
		float glass = 1.0 - smoothstep(-0.06, 0.04, rim);
		float seal = band(rim, 0.15, 0.08);
		float hinge = length(p - vec2(0.128, -0.003));
		float pin = band(hinge, 0.005, pixel);
		float collar = band(hinge, 0.008, pixel);
		vec3 frame = mix(brass, vec3(0.026, 0.013, 0.009), max(seal, collar));
		frame = mix(frame, vec3(0.56, 0.35, 0.14), pin);
		float fresnel = pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 3.0);
		vec3 lens = mix(vec3(0.004, 0.019, 0.024), vec3(0.019, 0.108, 0.103), smoothstep(-0.6, 0.9, q.y));
		// A curved reflection moves across the lenses as the viewer turns.
		float arc = q.y + 0.46 - 0.27 * q.x * q.x - 0.6 * reflect(-VIEW, n).y;
		float glint = band(arc, 0.008, 0.10) * 0.3 + band(arc + 0.20, 0.02, 0.32);
		lens += vec3(0.18, 0.34, 0.38) * (fresnel + glint * (0.12 + 0.10 * worn));
		lens *= 1.0 - 0.62 * smoothstep(-0.43, -0.02, rim);
		ALBEDO = mix(frame, lens, glass);
		METALLIC = mix(0.65, 0.15, glass);
		ROUGHNESS = mix(0.56 - 0.22 * worn, 0.13 + 0.08 * patches, glass);
		relief = (grain * 0.035 - seal * 0.21 + pin * 0.35) * (1.0 - glass) * 0.001;
	} else {
		// Two opposite UV islands carry the backs of the gloves. Cut a tapered,
		// stitched panel for each forearm and leave the palms and fingers plain.
		vec2 p = uv.x < 0.45 ? uv : vec2(uv.x - 0.45, 1.015 - uv.y);
		float x = p.x - 0.135 - (p.y - 0.55) * 0.18;
		float y = p.y - 0.572;
		float side = abs(x) - 0.064 + y * 0.17;
		float end = abs(y) - 0.107 + abs(x) * 0.32;
		float edge = max(side, end);
		float panel = 1.0 - smoothstep(-0.002, 0.001, edge);
		float welt = band(edge + 0.004, 0.003, pixel);
		float thread = side > end ? y : x;
		float stitch = band(edge + 0.011, 0.001, pixel) * smoothstep(0.02, 0.48, cos(thread * 505.0));
		stitch *= 1.0 - smoothstep(0.003, 0.008, pixel);
		float stud = length(vec2(abs(x) - 0.036, abs(y) - 0.074));
		float rivet = band(stud, 0.005, pixel);
		float crease = sin(p.y * 170.0 + patches * 9.0) * band(p.y - 0.71, 0.033, 0.06);
		vec3 hide = mix(vec3(0.037, 0.016, 0.01), vec3(0.094, 0.042, 0.021), worn);
		hide *= 1.0 + 0.55 * panel - 0.57 * welt + 0.20 * grain + 0.16 * crease;
		hide *= 1.0 - 0.7 * band(stud, 0.008, pixel);
		ALBEDO = mix(mix(hide, vec3(0.25, 0.135, 0.06), stitch), brass, rivet);
		ROUGHNESS = 0.81 - 0.17 * worn + 0.11 * grain - 0.29 * rivet;
		METALLIC = 0.55 * rivet;
		relief = (grain * 0.12 + panel * 0.66 - welt * 0.26 + stitch * 0.27 + crease * 0.28 + rivet * 0.85) * 0.001;
	}
	// Perturb the surface in view space using the height change per metre.
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 across = cross(dy, n);
	vec3 up = cross(n, dx);
	float area = dot(dx, across);
	vec3 slope = across * dFdx(relief) + up * dFdy(relief);
	NORMAL = normalize(n - sign(area) * slope / max(abs(area), 0.00000001));
}
