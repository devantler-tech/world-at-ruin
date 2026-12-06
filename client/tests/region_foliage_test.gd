extends Node

## Pin the authored cover profiles and continuous boundary blending. The
## foliage render test binds those choices to the shipped placement records,
## including prop kinds, total count, landmark clearances, and collision.

const EXPECTED_DENSITY_MULTIPLIERS := [1.0, 0.55, 0.70, 1.25]
const EXPECTED_KIND_MULTIPLIERS := [
	[1.0, 1.0, 1.0, 1.0],
	[0.35, 0.45, 0.85, 1.45],
	[0.45, 0.30, 1.65, 1.25],
	[1.25, 0.75, 0.55, 1.15],
]

var _failures: Array[String] = []


func _ready() -> void:
	_test_authored_profiles()
	_test_boundary_profiles_follow_all_region_shares()

	if _failures.is_empty():
		print("TEST PASS — every region keeps its authored foliage profile and blends at boundaries")
	else:
		for failure in _failures:
			printerr("FAIL: %s" % failure)
		printerr("TEST FAIL — regional foliage (%d)" % _failures.size())
	get_tree().quit(0 if _failures.is_empty() else 1)


func _test_authored_profiles() -> void:
	var sites := GroundRegions.sites(WorldGen.WORLD_SEED, WorldGen.SIZE)
	var sampled: Array[int] = []
	for site in sites:
		var at := GroundRegions.region_for(sites, site.x, site.z)
		if int(at[&"region"]) != site.region or float(at[&"blend"]) < 1.0:
			continue
		sampled.append(site.region)
		var profile := GroundRegions.foliage_for(sites, site.x, site.z)
		var expected_density: float = EXPECTED_DENSITY_MULTIPLIERS[site.region]
		if not is_equal_approx(float(profile[&"density"]), expected_density):
			_fail("region %d lost its authored foliage density" % site.region)
		var actual_kinds: Array = profile[&"kinds"]
		var expected_kinds: Array = EXPECTED_KIND_MULTIPLIERS[site.region]
		for kind in FoliageGen.KIND_COUNT:
			if not is_equal_approx(float(actual_kinds[kind]), float(expected_kinds[kind])):
				_fail("region %d lost its authored multiplier for kind %d" % [site.region, kind])
	for region_index in GroundRegions.REGIONS.size():
		if region_index not in sampled:
			_fail("region %d has no sampled core" % region_index)


func _test_boundary_profiles_follow_all_region_shares() -> void:
	var sites := GroundRegions.sites(WorldGen.WORLD_SEED, WorldGen.SIZE)
	var probe := _blended_probe(sites)
	if probe == Vector2(INF, INF):
		_fail("shipped region layout has no blended foliage probe")
		return

	var at := GroundRegions.region_for(sites, probe.x, probe.y)
	var shares: PackedFloat32Array = at[&"shares"]
	var want_density := 0.0
	var want_kinds := [0.0, 0.0, 0.0, 0.0]
	for region_index in GroundRegions.REGIONS.size():
		var share := shares[region_index]
		if share <= 0.0:
			continue
		var region: Dictionary = GroundRegions.REGIONS[region_index]
		want_density += float(region[&"foliage_density"]) * share
		var kinds: Array = region[&"foliage_kinds"]
		for kind in FoliageGen.KIND_COUNT:
			want_kinds[kind] += float(kinds[kind]) * share

	var got := GroundRegions.foliage_for(sites, probe.x, probe.y)
	if not is_equal_approx(float(got[&"density"]), want_density):
		_fail("boundary density follows the owner instead of continuous region shares")
	var got_kinds: Array = got[&"kinds"]
	for kind in FoliageGen.KIND_COUNT:
		if not is_equal_approx(float(got_kinds[kind]), float(want_kinds[kind])):
			_fail("boundary kind %d follows the owner instead of continuous region shares" % kind)



func _blended_probe(sites: Array[GroundRegions.Site]) -> Vector2:
	for z_step in range(-50, 51):
		for x_step in range(-50, 51):
			var probe := Vector2(x_step * 2.0, z_step * 2.0)
			var at := GroundRegions.region_for(sites, probe.x, probe.y)
			var blend: float = at[&"blend"]
			if blend >= 0.55 and blend <= 0.85:
				return probe
	return Vector2(INF, INF)



func _fail(message: String) -> void:
	_failures.append(message)
