extends "res://tools/plate_crossing_sweep.gd"
## Choose paths from the actual polygons before walking any of them.
## Reverse each grade and keep both gaits on exactly the same line.

const SEED := 5481409
const PER_KIND := 32
const KINDS := ["top", "lip", "boundary", "junction"]
var routes: Array[Dictionary] = []
var cracks: Array[Vector2] = []


func _pick_routes() -> bool:
	var tops := _world.ground_plate_tops()
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var order := range(tops.size())
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: int = order[i]
		order[i] = order[j]
		order[j] = tmp
	for kind: String in KINDS:
		var count := 0
		for index: int in order:
			var polygon: PackedVector2Array = tops[index].polygon
			var centre := ExposedSlabGeometry.centroid(polygon)
			if absf(centre.x) > 93.0 or absf(centre.y) > 93.0:
				continue
			if _choose(kind, index, polygon, centre, count):
				count += 1
			if count == PER_KIND:
				break
		print("PATHS ", kind, " ", count)
		if count < PER_KIND:
			return false
	# In addition to ash just beyond each lip, stand in a narrow gap
	# bounded by two different raised tops on each layout.
	var regional := OS.get_environment("WAR_REGION_STONE") == "1"
	cracks.append(Vector2(-0.50, 2.50) if regional else Vector2(1.57, 0.10))
	return true


func _choose(kind: String, index: int, polygon: PackedVector2Array, centre: Vector2, count: int) -> bool:
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		if a.distance_to(b) < 0.45:
			continue
		var edge := PlateProbeSupport.edge(a, b, centre)
		var axis: Vector2 = edge.outward
		var point: Vector2 = edge.mid
		var outside := point + axis * 0.05
		var other := _world.ground_plate_at(outside.x, outside.y)
		var distance := 1.15
		match kind:
			"top":
				point = centre
				distance = 0.45
				if not _same_top(index, point, axis, distance):
					continue
			"lip":
				if other >= 0:
					continue
			"boundary":
				if other < 0 or other == index:
					continue
			"junction":
				if not _triple(a):
					continue
				point = a
				axis = (a - centre).normalized()
		if kind == "lip" or kind == "boundary":
			axis = axis.rotated(deg_to_rad([0, 30, -45, 60][count % 4]))
		var u := point - axis * distance
		var v := point + axis * distance
		if not _open(u, v):
			continue
		var grade := _height(v) - _height(u)
		if absf(grade) < 0.015:
			continue
		if kind == "lip" and (not _open(point + axis * 3.05, u) or not _open(point + axis * 3.3, u)):
			continue
		for sprint in [false, true]:
			_add(kind + "-up", u if grade > 0 else v, v if grade > 0 else u, sprint)
			_add(kind + "-down", v if grade > 0 else u, u if grade > 0 else v, sprint)
			if kind == "lip":
				var start := point + axis * (3.3 if sprint else 3.05)
				_add("jump", start, u, sprint)
		if kind == "lip":
			cracks.append(outside)
		return true
	return false


func _height(p: Vector2) -> float:
	return _world.walkable_height_at(p.x, p.y)


func _same_top(index: int, p: Vector2, axis: Vector2, distance: float) -> bool:
	for d: float in [-distance, distance]:
		var sample := p + axis * d
		if _world.ground_plate_at(sample.x, sample.y) != index:
			return false
	return true


func _triple(p: Vector2) -> bool:
	var seen := {}
	for i in 12:
		var probe := p + Vector2.from_angle(i * TAU / 12.0) * 0.06
		seen[_world.ground_plate_at(probe.x, probe.y)] = true
	return seen.size() == 3 and not seen.has(-1)


func _open(a: Vector2, b: Vector2) -> bool:
	for k in 13:
		var at := a.lerp(b, k / 12.0)
		if _world.cave_protects(at.x, at.y) or _world.surface_height_at(at.x, at.y) <= WorldGen.NO_GROUND:
			return false
	return _clear(a, b)


func _add(label: String, a: Vector2, b: Vector2, sprint: bool) -> void:
	routes.append({"name": label, "seed": SEED + routes.size(), "start": [a.x, a.y],
		"end": [b.x, b.y], "sprint": sprint, "jump": label == "jump"})
