shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Both cloth and forged fittings gather ash. The same pits interrupt a
// polished highlight and catch light on their lips as the wearer moves.
uniform vec4 tint : source_color;
uniform float metal : hint_range(0.0, 1.0);
uniform float roughness : hint_range(0.0, 1.0);
uniform float wear : hint_range(0.0, 1.0);
uniform bool use_dye = false;

float hash_corner(vec3 p) {
	p = fract(p * vec3(0.1031, 0.11369, 0.13787));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

float grain(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 a = vec4(hash_corner(i), hash_corner(i + vec3(1,0,0)),
		hash_corner(i + vec3(0,1,0)), hash_corner(i + vec3(1,1,0)));
	vec4 b = vec4(hash_corner(i + vec3(0,0,1)), hash_corner(i + vec3(1,0,1)),
		hash_corner(i + vec3(0,1,1)), hash_corner(i + vec3(1,1,1)));
	vec4 layer = mix(a, b, f.z);
	return mix(mix(layer.x, layer.y, f.x), mix(layer.z, layer.w, f.x), f.y);
}

void fragment() {
	vec3 p = vec3(UV, UV2.x);
	float footprint = length(fwidth(p));
	float detail = 1.0 - smoothstep(0.001, 0.005, footprint);
	float mottling = grain(p * 21.0);
	float tooling = grain(p * 126.0 + 0.42 * mottling);
	float pits = mix(0.5, grain(p * 415.0), detail);
	float warp = sin(2010.0 * (p.x + p.z * 0.73) + 2.0 * tooling);
	float weft = sin(1680.0 * (p.y - p.z * 0.31));
	float weave = detail * (warp * weft + 0.28 * weft);
	float cuts = smoothstep(0.77, 0.91, grain(p * vec3(47, 600, 145))) * detail;
	float oxide = wear * smoothstep(0.38, 0.67, 0.55 * mottling + 0.29 * tooling + 0.16 * pits);
	float relief = tooling * 0.46 + pits * 0.31 + mix(0.11 * weave, -cuts, metal);
	vec3 base = tint.rgb * (use_dye ? COLOR.rgb : vec3(1.0));
	vec3 scuff = mix(vec3(0.34, 0.27, 0.16), vec3(0.22, 0.091, 0.037), metal);
	vec3 patina = mix(base, base * 0.48 + scuff * 0.36, oxide);
	float lightness = 0.65 + 0.39 * mottling + 0.41 * (relief + cuts * metal);
	ALBEDO = patina * lightness + 0.09 * metal * cuts;
	METALLIC = metal * (1.0 - 0.83 * oxide);
	ROUGHNESS = clamp(roughness + 0.29 * oxide - 0.23 * (relief - 0.39), 0.17, 0.96);

	// Screen derivatives of the relief give a small surface gradient in
	// view space, including on cut faces without a UV tangent.
	vec3 n = normalize(NORMAL);
	vec3 across = cross(dFdy(VERTEX), n);
	vec3 along = cross(n, dFdx(VERTEX));
	float area = dot(dFdx(VERTEX), across);
	vec3 slope = across * dFdx(relief) + along * dFdy(relief);
	NORMAL = normalize(n - 0.00087 * sign(area) * slope / max(abs(area), 0.0000001));
}
