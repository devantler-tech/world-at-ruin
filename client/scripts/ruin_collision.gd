class_name RuinCollision
extends RefCounted
## Prediction counterpart of server/sim/ruins.go. All contacts are integer
## millimetres. Read once before replay, never query the live physics scene.

const REGISTRY := "res://registries/ruin_footprints.json"
const CELL := 4000
const MAX_EXTENT := 1000000
const MAX_RADIUS := 100000
const MAX_SPAN := 16000


class Shape:
	var points: Array[Vector2i] = []
	var lo := Vector2i(MAX_EXTENT, MAX_EXTENT)
	var hi := -lo


var _shapes: Array[Shape] = []
var _cells: Dictionary[Vector2i, Array] = {}


static func load_layout() -> RuinCollision:
	var file := FileAccess.open(REGISTRY, FileAccess.READ)
	if file == null or file.get_length() > (1 << 20):
		return null
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
		return null
	return from_layout(json.data)


static func from_layout(layout: Dictionary) -> RuinCollision:
	if layout.size() != 3 or not _coordinate(layout.get("version")) or not _coordinate(layout.get("seed")):
		return null
	if layout.version != 1 or layout.seed != 1409:
		return null
	var rings: Variant = layout.get("polygons")
	if not rings is Array or rings.is_empty() or rings.size() > 4096:
		return null
	var ruins := RuinCollision.new()
	for ring in rings:
		if not ring is Array or not ruins._insert(ring):
			return null
	return ruins


static func _coordinate(n: Variant) -> bool:
	# JSON decodes numbers as floats. Narrow only integral millimetres in bounds.
	return (n is int or n is float) and n >= -MAX_EXTENT and n <= MAX_EXTENT and n == int(n)


func _insert(ring: Array) -> bool:
	if ring.size() < 3 or ring.size() > 64:
		return false
	var shape := Shape.new()
	for pair in ring:
		if not pair is Array or pair.size() != 2 or not _coordinate(pair[0]) or not _coordinate(pair[1]):
			return false
		var point := Vector2i(int(pair[0]), int(pair[1]))
		shape.points.append(point)
		shape.lo = shape.lo.min(point)
		shape.hi = shape.hi.max(point)
	var size := shape.hi - shape.lo
	if size.x > MAX_SPAN or size.y > MAX_SPAN:
		return false
	# All other points strictly left of every edge, including the closing edge.
	for j in ring.size():
		var a := shape.points[j]
		var next := (j + 1) % ring.size()
		var edge := shape.points[next] - a
		for k in ring.size():
			var v := shape.points[k] - a
			if k != j and k != next and edge.x * v.y <= edge.y * v.x:
				return false
	_shapes.append(shape)
	for x in range(_floor_div(shape.lo.x, CELL), _floor_div(shape.hi.x, CELL) + 1):
		for z in range(_floor_div(shape.lo.y, CELL), _floor_div(shape.hi.y, CELL) + 1):
			_cells.get_or_add(Vector2i(x, z), []).append(shape)
	return true


static func _floor_div(a: int, b: int) -> int:
	@warning_ignore("integer_division")
	return a / b - int(a < 0 and a % b != 0)


## Edges span at most 16000 mm per component. Even length² times radius²
## fits in a signed int (5.12e18), above the movement speed square limit.
static func _root(n: int) -> int:
	if n < 2:
		return n
	var x := n
	@warning_ignore("integer_division")
	var y := (x + 1) / 2
	while y < x:
		x = y
		@warning_ignore("integer_division")
		y = (x + n / x) / 2
	return x


static func _ceil_root(n: int) -> int:
	var v := _root(n)
	return v + int(v * v < n)


## Open forbidden interval at transverse coordinate p. The capsule touches
## either a vertex arc or an outward offset edge. Swapping axes flips winding.
static func _span(shape: Shape, axis: int, p: int, radius: int) -> Vector2i:
	var other := 1 - axis
	var winding := 1 if axis == 0 else -1
	var low := 2 * MAX_EXTENT
	var high := -low
	var rr := radius * radius
	var a := shape.points[-1]
	for b in shape.points:
		var offset := p - a[other]
		var d := rr - offset * offset
		if d > 0:
			var reach := _ceil_root(d)
			low = mini(low, a[axis] - reach)
			high = maxi(high, a[axis] + reach)
		var dx := b[axis] - a[axis]
		var dz := b[other] - a[other]
		if dz != 0:
			# Test the finite edge after its transverse shift of -m / length.
			var length_sq := dx * dx + dz * dz
			var m := winding * dx * radius
			@warning_ignore("integer_division")
			var f := _root(m * m / length_sq)
			var c := f + int(f * f * length_sq < m * m)
			if m < 0:
				var previous := f
				f = -c
				c = -previous
			if p >= mini(a[other], b[other]) - f and p <= maxi(a[other], b[other]) - c:
				var num := winding * dx * offset + _ceil_root(length_sq * rr)
				var delta := -_floor_div(-num, absi(dz))
				if winding * dz > 0:
					high = maxi(high, a[axis] + delta)
				else:
					low = mini(low, a[axis] - delta)
		a = b
	return Vector2i(low, high)


func _candidates(axis: int, left: int, right: int, p: int, radius: int) -> Array:
	var lo := Vector2i(_floor_div(left, CELL), _floor_div(p - radius, CELL))
	var hi := Vector2i(_floor_div(right, CELL), _floor_div(p + radius, CELL))
	if axis == 1:
		lo = Vector2i(lo.y, lo.x)
		hi = Vector2i(hi.y, hi.x)
	if (hi.x - lo.x + 1) * (hi.y - lo.y + 1) > 64:
		return _shapes
	var hits := []
	for x in range(lo.x, hi.x + 1):
		for z in range(lo.y, hi.y + 1):
			hits.append_array(_cells.get(Vector2i(x, z), []))
	return hits


## Return (stop, low, high). Unequal low and high mean the start is embedded.
## Repeated visits across grid cells are safe because only extrema matter.
func _axis(axis: int, start: int, target: int, p: int, radius: int) -> Vector3i:
	var left := mini(start, target) - radius
	var right := maxi(start, target) + radius
	var other := 1 - axis
	var result := Vector3i(target, start, start)
	for shape: Shape in _candidates(axis, left, right, p, radius):
		if shape.lo[axis] >= right or shape.hi[axis] <= left:
			continue
		if shape.lo[other] >= p + radius or shape.hi[other] <= p - radius:
			continue
		var span := _span(shape, axis, p, radius)
		if start <= span.x:
			result.x = mini(result.x, span.x)
		elif start >= span.y:
			result.x = maxi(result.x, span.y)
		else:
			result.y = mini(result.y, span.x)
			result.z = maxi(result.z, span.y)
	return result


## Find the nearest free centre in bounds, preferring -X,+X,-Z,+Z on ties.
func _eject(pos: Dictionary, radius: int, spec: Dictionary) -> Dictionary:
	var best := pos.duplicate()
	var distance := 2 * MAX_EXTENT + 1
	for axis in 2:
		var key := "x" if axis == 0 else "z"
		var start: int = pos[key]
		var p: int = pos["z" if axis == 0 else "x"]
		for dir: int in [-1, 1]:
			var at := start
			while at >= spec["min_" + key] and at <= spec["max_" + key] and dir * (at - start) < distance:
				var hit := _axis(axis, at, at, p, radius)
				if hit.y == hit.z:
					distance = dir * (at - start)
					best = pos.duplicate()
					best[key] = at
					break
				at = hit.y if dir < 0 else hit.z
	return best


## GroundStep has validated both positions and clamped the target already.
func constrain(position: Dictionary, target: Dictionary, radius: int, spec: Dictionary) -> Dictionary:
	if radius <= 0:
		return target
	if radius > MAX_RADIUS:
		return position
	for key: String in ["x", "z"]:
		var lo: int = spec["min_" + key]
		var hi: int = spec["max_" + key]
		if lo < -MAX_EXTENT or hi > MAX_EXTENT or position[key] < lo or position[key] > hi:
			return position
		if target[key] < lo or target[key] > hi:
			return position
	var hit := _axis(0, position.x, target.x, position.z, radius)
	if hit.y != hit.z:
		return _eject(position, radius, spec)
	var z := _axis(1, position.z, target.z, hit.x, radius).x
	return {"x": hit.x, "y": target.y, "z": z}
