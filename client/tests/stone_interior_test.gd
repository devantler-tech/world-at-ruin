extends Node
## The cheap stone lookup can skip a blend only when no second site
## contributes. Compare with the full all-region calculation throughout.


func _ready() -> void:
	var regions := load("res://scripts/ground_regions.gd") as Script
	if not regions.has_method("_stone_interior"):
		_fail("missing the single-site stone lookup")
		return
	var sites: Array[GroundRegions.Site] = [
		GroundRegions.Site.new(-10.0, 0.0, 0),
		GroundRegions.Site.new(10.0, 0.0, 2),
	]
	# Here the difference in distances is twice the distance from x = 0.
	var edge := GroundRegions.BLEND_BAND * 0.5
	for side in [-1, 1]:
		for x: float in [0.0, edge - 0.001, edge, edge + 0.0004, edge + 0.001]:
			var expected := (0 if side < 0 else 2) if x > edge + 0.0005 else -1
			if regions.call("_stone_interior", sites, side * x, 0.0) != expected:
				_fail("wrong band decision at x = %.6f" % (side * x))
				return
	var skipped := 0
	var total := 0
	for seed_value in [0, 1409, -701, 9815]:
		var dealt := GroundRegions.sites(seed_value, WorldGen.SIZE)
		for x in range(-110, 111, 5):
			for z in range(-110, 111, 5):
				var full := GroundRegions.region_for(dealt, x, z)
				var reference := Vector2(1.0 - GroundRegions._scalar_profile(full, &"stone_density"),
					1.0 - GroundRegions._scalar_profile(full, &"stone_scour"))
				if GroundRegions.stone_for(dealt, x, z) != reference:
					_fail("profile changed for seed %d at (%d, %d)" % [seed_value, x, z])
					return
				total += 1
				if regions.call("_stone_interior", dealt, x, z) >= 0:
					skipped += 1
	if skipped * 2 <= total or skipped == total:
		_fail("expected mostly unblended sites and some boundaries, got %d of %d" % [skipped, total])
		return
	print("TEST PASS: %d stone profiles agree, %d need no blend" % [total, skipped])
	get_tree().quit(0)


func _fail(reason: String) -> void:
	print("TEST FAIL: " + reason)
	get_tree().quit(1)
