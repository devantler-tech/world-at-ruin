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
	SPECULAR = 0.5;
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
		// The lower facet rolls into each cut. Keep the recesses dull,
		// with a narrow polished edge to catch the grazing light.
		float roll = band(lip - 0.2, 0.0, 0.24) * scales;
		float polish = smoothstep(0.46, 0.95, worn + 0.57 * roll);
		vec3 iron = mix(vec3(0.031, 0.039, 0.051), vec3(0.16, 0.18, 0.19), worn);
		iron = mix(iron, vec3(0.19, 0.062, 0.025), smoothstep(0.82, 0.98, worn));
		iron *= 0.87 - 0.62 * groove + 1.35 * rub * worn - 0.6 * border;
		ALBEDO = mix(iron, brass, trim);
		METALLIC = 0.55 + 0.24 * polish;
		ROUGHNESS = 0.69 - 0.32 * polish + 0.09 * grain;
		relief = (grain * 0.055 + trim * 0.56 - groove * 0.18 + roll * 0.85) * 0.001;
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
		vec3 frame = mix(brass * 0.84, vec3(0.026, 0.013, 0.009), max(seal, collar));
		frame = mix(frame, vec3(0.56, 0.35, 0.14), pin);
		float fresnel = pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 3.0);
		vec3 lens = mix(vec3(0.004, 0.019, 0.024), vec3(0.019, 0.108, 0.103), smoothstep(-0.6, 0.9, q.y));
		// A curved reflection moves across the lenses as the viewer turns.
		float arc = q.y + 0.27 - 0.35 * q.x * q.x - 0.43 * reflect(-VIEW, n).y;
		float glint = band(arc, 0.005, 0.11) + band(arc + 0.20, 0.02, 0.25) * 0.35;
		lens += vec3(0.18, 0.34, 0.38) * (fresnel + glint * (0.42 + 0.22 * worn));
		lens *= 1.0 - 0.72 * smoothstep(-0.56, -0.04, rim);
		ALBEDO = mix(frame, lens, glass);
		METALLIC = mix(0.65, 0.15, glass);
		ROUGHNESS = mix(0.57 - 0.22 * worn, 0.13 + 0.08 * patches, glass);
		// A pressed brass rebate follows the glass all the way around.
		float rebate = band(rim - 0.25, 0.01, 0.16);
		relief = (grain * 0.035 - seal * 0.31 + pin * 0.45 + rebate * 0.39) * (1.0 - glass) * 0.001;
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
		float creases = p.y * 177.0 + 1.75 * cos(33.0 * x) + patches * 1.8;
		float crease = sin(creases) * band(p.y - 0.71, 0.043, 0.065);
		float ridge = band(edge + 0.028, 0.003, 0.018) * panel;
		vec3 hide = mix(vec3(0.037, 0.016, 0.01), vec3(0.094, 0.042, 0.021), worn);
		hide *= 0.83 + 0.45 * panel - 0.53 * welt + 0.20 * grain + 0.28 * crease;
		hide *= 1.0 - 0.7 * band(stud, 0.008, pixel);
		ALBEDO = mix(mix(hide, vec3(0.25, 0.135, 0.06), stitch), brass, rivet);
		ROUGHNESS = 0.89 - 0.15 * worn + 0.11 * grain - 0.29 * rivet - 0.16 * ridge - 0.12 * crease;
		SPECULAR = 0.47;
		METALLIC = 0.55 * rivet;
		relief = (grain * 0.12 + panel * 0.8 - welt * 0.38 + stitch * 0.47 +
			crease * 1.28 + ridge * 1.16 + rivet * 1.14) * 0.001;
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
