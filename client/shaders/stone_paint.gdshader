shader_type spatial;
// One material reads the completed bake. The bed and slab
// instances keep their vertex tint, normals, lighting and depth.
uniform sampler2DArray stone_tiles : filter_linear_mipmap_anisotropic, repeat_disable;
uniform int stone_tile_count;
uniform float bed_size;
uniform float albedo_probe = 1.0;
uniform float crack_relief: hint_range(0.0, 3.0) = 1.1;
uniform sampler2D grit : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 ash_color: source_color = vec3(0.50, 0.46, 0.40);
#include "res://shaders/stone_lip.gdshaderinc"
#include "res://shaders/terrain_surface.gdshaderinc"
#include "res://shaders/ground_stone_regions.gdshaderinc"
uniform sampler2D drift_lattice : filter_linear, repeat_disable;
varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	lip_profile = vec2(0.0);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	if (world_normal.y < 0.1) {
		float rise = world_pos.y - bed_height(world_pos.xz);
		lip_profile = vec2(rise, step(0.0, rise));
		world_pos.xz -= world_normal.xz * 0.01;
		world_normal = normalize(world_normal + vec3(0.0, 1.1, 0.0));
	}
}

// A quad spanning the wrap can select the coarsest mip on some drivers.
// In that narrow strip use the area of the unwrapped footprint.
vec4 sample_paint(vec3 uv, vec2 dx, vec2 dy, bool border) {
	if (border) {
		float span = 272.0 * sqrt(length(dx) * length(dy));
		return textureLod(stone_tiles, uv, log2(max(1.0, span)));
	}
	return textureGrad(stone_tiles, uv, dx, dy);
}

// Each octave is one bilinear read of the same four salt-43 corners.
// Filter the continuous drift before applying the contact and slope ceiling.
float sheet_at(vec2 xz, float slope) {
	vec2 p = xz * 0.055;
	float drift = 0.0;
	float gain = 0.5;
	for (int i = 0; i < 3; i++) {
		vec2 f = fract(p);
		vec2 uv = (floor(p) + f * f * (3.0 - 2.0 * f) + 32.5) / 64.0;
		drift += gain * textureLod(drift_lattice, uv, 0.0).r;
		gain *= 0.5;
		p *= 2.03;
	}
	vec2 thresholds = region_stone_enabled ? regional_stone_thresholds(xz) : vec2(0.47, 0.34);
	vec2 edge = vec2(drift, slope + (drift - 0.5) * 0.22) - thresholds;
	vec2 width = clamp(1.2 * fwidth(edge), vec2(0.035), vec2(0.25));
	vec2 contact = smoothstep(-width, width, edge);
	return min(1.0, contact.x + contact.y);
}

// The index is relative to the baker's 5x5 window at the texel centre.
// Recover the exact centre, not a quantised line at the texel centre.
vec4 read_cell(float code, vec2 base, vec2 uv) {
	float bits = round(code * 255.0);
	float index = mod(bits, 32.0);
	vec2 local = vec2(mod(index, 5.0), floor(index / 5.0));
	vec2 id = base + local - 2.0;
	vec2 centre = id + 0.15 + 0.7 * vec2(terrain_cell_hash(id, 0u), terrain_cell_hash(id, 7u));
	return vec4(centre, distance(uv, centre), floor(bits / 32.0));
}

void order_pair(inout vec4 a, inout vec4 b) {
	vec4 first = a.z <= b.z ? a : b;
	b = a.z <= b.z ? b : a;
	a = first;
}

void fragment() {
	float count = float(stone_tile_count);
	vec2 chart = (world_pos.xz / bed_size + 0.5) * count;
	vec2 dx = dFdx(chart);
	vec2 dy = dFdy(chart);
	vec2 tile = clamp(floor(chart), vec2(0.0), vec2(count - 1.0));
	vec2 local = chart - tile;
	vec2 reach = abs(local - 0.5) + abs(dx) + abs(dy);
	bool border = max(reach.x, reach.y) >= 0.5;
	vec2 uv = (local * 256.0 + 8.0) / 272.0;
	float layer = 2.0 * (tile.y * count + tile.x);
	dx *= min(0.65 * 256.0, 8.0 / max(length(dx), 1e-6)) / 272.0;
	dy *= min(0.65 * 256.0, 8.0 / max(length(dy), 1e-6)) / 272.0;
	vec4 paint = sample_paint(vec3(uv, layer), dx, dy, border);
	// One periodic, mipmapped sample supplies the three original finite
	// difference inputs. No per-pixel grain noise is needed.
	vec3 h = texture(grit, world_pos.xz * (6.2 / vec2(68.0, 34.0))).rgb;
	float dist = length(world_pos - CAMERA_POSITION_WORLD);
	float detail = 1.0 - smoothstep(45.0, 130.0, dist);
	vec2 tilt = (h.xx - h.yz) * (0.34 * detail);
	vec3 bump = vec3(tilt.x, 0.0, tilt.y);
	ALBEDO = COLOR.rgb * paint.rgb * 2.0 * albedo_probe * (1.0 + 0.14 * (h.x - 0.5) * detail);
	ROUGHNESS = clamp(paint.a - 0.06 * (h.x - 0.5) * detail, 0.0, 1.0);
	SPECULAR = 0.18;

	// Re-evaluate only the three stored sites. A sheet below 1/100 can
	// already saturate the relief, so neither the mask nor the resulting
	// occlusion can be rounded or evaluated at the tile's resolution.
	vec2 p = world_pos.xz * 0.85;
	vec2 texel = local * 256.0 + 8.0;
	vec2 centre = p + (0.5 - fract(texel)) * (0.85 * bed_size / (count * 256.0));
	vec3 ids = texelFetch(stone_tiles, ivec3(ivec2(floor(texel)), int(layer) + 1), 0).rgb;
	vec4 a = read_cell(ids.r, floor(centre), p);
	vec4 b = read_cell(ids.g, floor(centre), p);
	vec4 c = read_cell(ids.b, floor(centre), p);
	order_pair(a, b);
	order_pair(b, c);
	order_pair(a, b);
	vec4 neighbor = a.w == b.w ? c : b;
	float joint = a.w == neighbor.w ? 1.0 : neighbor.z - a.z;
	float sheet = sheet_at(world_pos.xz, clamp(1.0 - normalize(world_normal).y, 0.0, 1.0));
	vec3 slab = mod(vec3(a.w, b.w, c.w), 2.0);
	vec2 footprint = fwidth(p);
	float width = max(footprint.x, footprint.y);
	float resolved = 1.0 - smoothstep(0.30, 0.85, width);
	vec2 g = (p - b.xy) / max(b.z, 1e-6) - (p - a.xy) / max(a.z, 1e-6);
	float span = abs(dot(g, dFdx(p))) + abs(dot(g, dFdy(p)));
	float blend = terrain_plate_edge_blend(a.z, b.z, 2.0 * span);
	vec3 weights = terrain_plate_blend_weights(a.z, b.z, c.z, blend, width);
	vec2 tilt_joint;
	float variance;
	terrain_plate_seam_relief(p, a.xy, neighbor.xy, 0.032, 0.85,
		sheet * slab.x, sheet * slab.y, sheet * slab.z, span, a.z, a.z + joint, c.z,
		width, fwidth(joint), weights, 0.0, 0.0, 0.0, sheet, resolved, blend,
		tilt_joint, variance);
	float cover = textureLod(stone_tiles, vec3(uv, layer + 1.0), 0.0).a;
	float gain = crack_relief * (1.0 - cover) * detail;
	bump.xz += tilt_joint * gain;
	stone_wear(dist, h.x, h.y, h.z, width, joint, neighbor.xy - a.xy,
		sheet * slab.y, COLOR.rgb, ALBEDO, bump);
	ALBEDO /= 1.0 + 7.0 * variance * gain * gain;
	vec3 normal = normalize(world_normal) + bump;
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
}
