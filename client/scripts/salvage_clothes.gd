class_name SalvageClothes
extends RefCounted
## The kit is a dress form. Use its fitted cloth as the lining for a jack,
## trousers or boot, then cut new panels over it. Every detail is skinned,
## including the upturned edges and the bright metal lips on the plates.

const JACKETS := ["cinder_jack", "kiln_mantle"]
const TROUSERS := ["fen_breeches", "shard_chausses"]
const WRAPS := ["ferry_apron", "split_kilt", "brass_tassets"]
const BELTS := ["knot_sash", "toll_belt", "plate_girdle"]
const CUFFS := ["bell_bracers", "thorn_guards"]

var _pattern: SalvagePattern
var _iron := WardrobeGear.material(Color("5b7176"), 0.63, 0.44, 0.38)
var _brass := WardrobeGear.material(Color("cc9250"), 0.57, 0.42, 0.33)
var _hide := WardrobeGear.material(Color("5b382b"), 0.03, 0.57)
var _bone := WardrobeGear.material(Color("d9c198"), 0.12, 0.52)
var _madder := WardrobeGear.material(Color("943d2b"))
var _woad := WardrobeGear.material(Color("345557"))


static func build(piece_name: String) -> MeshInstance3D:
	return SalvageClothes.new()._make(piece_name)


func _make(piece_name: String) -> MeshInstance3D:
	if piece_name in JACKETS:
		_start("shirt_ragged")
		_coat(piece_name == "kiln_mantle")
	elif piece_name in TROUSERS:
		_start("pants_wool")
		_legs(piece_name == "fen_breeches")
	elif piece_name == "rime_greaves":
		_start("boots_worn")
		_boots()
	elif piece_name in WRAPS or piece_name in BELTS:
		_start("pants_wool", func(p: Vector3) -> bool: return p.y > 0.56)
		_pattern.drape = true
		if piece_name in WRAPS:
			_wrap(piece_name)
		else:
			_waist(piece_name)
	elif piece_name in CUFFS:
		_body_pattern(func(p: Vector3) -> bool: return absf(p.x) > 0.29 and p.y > 0.95)
		_forearms(piece_name == "bell_bracers")
	elif piece_name == "reed_hat":
		_body_pattern(func(p: Vector3) -> bool: return p.y > 1.6)
		_hat()
	else:
		return null
	return _pattern.finish()


func _start(id: String, include: Callable = Callable()) -> void:
	var template := CharacterFactory.garment_mesh(id)
	_pattern = SalvagePattern.new(template, include)
	template.free()


func _body_pattern(include: Callable) -> void:
	var kit: Node = load(CharacterFactory.KIT_SCENE_PATH).instantiate()
	_pattern = SalvagePattern.new(KitAssembly.find_skinned_mesh(KitAssembly.find_skeleton(kit)), include)
	kit.free()


## Use the same parameterisation to turn a collar, hem or plate edge.
## A folded lip is still visible against the sky and from the reverse.
func _trim(material: Material, columns: int, shape: Callable, at: float, width: float,
		anchor: Callable = Callable()) -> void:
	_pattern.panel(material, columns, 3, func(u: float, v: float) -> Vector3:
		var outer: Vector3 = shape.call(u, at)
		var inner: Vector3 = shape.call(u, at + width)
		var edge: Vector3 = shape.call(u + 0.001, at) - outer
		var n := edge.cross(inner - outer).normalized() * signf(width)
		var lift := sin(v * PI) * 0.004 - 0.0007
		return outer.lerp(inner, v) + n * lift, anchor)


## This low crown is pleated where its two layers meet. The reed brim
## curves down in front and breaks upward on one side at the binding.
func _hat() -> void:
	var straw := WardrobeGear.material(Color("ab773c"), 0.0, 0.87, 0.4)
	var crown := func(_p: Vector3) -> Vector3: return Vector3(0, 1.67, 0.047)
	var roof := func(u: float, v: float) -> Vector3:
		var a := u * TAU
		var flute := 0.003 * sin(18 * a) * sin(v * PI)
		var r := 0.233 - v * 0.218 + flute
		var lift := (0.019 * sin(3 * a) - 0.018 * cos(a) + 0.014) * pow(1.0 - v, 4)
		return Vector3(sin(a) * r - 0.014 * v, 1.557 + lift + 0.143 * v, 0.047 + cos(a) * r * 1.08)
	_pattern.panel(straw, 72, 10, roof, crown)
	_pattern.panel(_hide, 72, 4, func(u: float, v: float) -> Vector3:
		return roof.call(u, v * 0.65) - Vector3.UP * 0.007, crown)
	_pattern.panel(_hide, 72, 2, func(u: float, v: float) -> Vector3:
		return roof.call(u, 0.0) - Vector3.UP * v * 0.007, crown)
	_trim(_bone, 72, roof, 0.0, 0.054, crown)
	_trim(_madder, 72, roof, 0.54, 0.13, crown)
	_trim(_brass, 72, roof, 0.655, 0.023, crown)
	_pattern.panel(_brass, 18, 5, func(u: float, v: float) -> Vector3:
		var r := 0.021 * cos(1.57 * v)
		return Vector3(r * sin(u * TAU) - 0.014, 1.695 + 0.019 * v, 0.047 + r * cos(u * TAU)), crown)


## The two cuffs taper along the baked elbow-to-wrist axis, never the world
## vertical. That places their rims across the wrist even in a raised guard.
func _forearms(bell: bool) -> void:
	for side: float in [-1.0, 1.0]:
		var elbow := Vector3(0.331 * side, 1.14, 0.020)
		var wrist := Vector3(0.453 * side, 1.016, 0.183)
		var axis := elbow.direction_to(wrist)
		var outer := Vector3(side, 1.0, 0.0).normalized()
		var lateral := axis.cross(outer).normalized()
		var cuff := func(u: float, v: float) -> Vector3:
			var a := u * TAU
			var h := 0.064 if bell else 0.13
			var radius := 0.031 + (1.0 - v) * (0.018 if bell else 0.011)
			if bell:
				radius += 0.021 * pow(1 - v, 4) + 0.002 * cos(10 * a)
			else:
				radius += 0.003 * sin(a + 13.0 * v)
			var centre := elbow + axis * lerpf(h, 0.244, v)
			return centre + radius * (outer * cos(a) + lateral * sin(a))
		_pattern.panel(_iron if bell else _madder, 30, 8, cuff)
		_trim(_brass, 30, cuff, 0.0, 0.12)
		_trim(_hide, 30, cuff, 0.75, 0.14)
		_trim(_brass if bell else _bone, 30, cuff, 1.0, -0.07)
		_pattern.panel(_hide, 30, 2, func(u: float, v: float) -> Vector3:
			var inside := elbow + axis * (0.064 if bell else 0.13)
			return cuff.call(u, 0.0).lerp(inside + axis * 0.016, 0.64 * v))
		_pattern.panel(_hide, 30, 2, func(u: float, v: float) -> Vector3:
			return cuff.call(u, 1.0).lerp(wrist - axis * 0.012, 0.62 * v))
		if bell:
			_trim(_hide, 30, cuff, 0.31, 0.16)
			continue
		# Three backward sweeping splinters with a hammered spine.
		for i in 3:
			var a := (i - 1) * 0.67
			var normal := outer * cos(a) + lateral * sin(a)
			var along := axis.cross(normal)
			var spike := func(u: float, v: float) -> Vector3:
				var h := 0.072 + 0.025 * absf(i - 1)
				var rise := 0.023 + 0.070 * pow(1.0 - v, 2)
				var radius := 0.001 + 0.017 * sin(v * 2.4)
				var rim := along * sin(u * TAU) + normal * cos(u * TAU) * 0.72
				return elbow + axis * lerpf(h, 0.215, v) + normal * rise + rim * radius
			_pattern.panel(_bone if i == 1 else _iron, 7, 5, spike)
			_trim(_brass, 7, spike, 0.73, 0.13)


func _coat(mantle: bool) -> void:
	_pattern.lining(_madder if mantle else _hide, func(p: Vector3) -> Vector3:
		var flare := smoothstep(0.0, 0.23, 1.127 - p.y)
		var radial := Vector3(p.x, 0, p.z - 0.032).normalized()
		var folds := 0.003 * sin(atan2(p.x, p.z - 0.03) * 14 + p.y * 3)
		return p + radial * (0.007 + folds + flare * 0.012))
	if mantle:
		_mantle()
		return
	# Three overlapping chevron lames. The upper one is deeply keeled.
	for i in 3:
		var plate := func(u: float, v: float) -> Vector3:
			var a := TAU * u
			var t := i + v
			var y := 1.024 + 0.087 * t - 0.052 * pow(absf(cos(a)), 6) - 0.012 * (1.0 - v)
			var r := 0.025 - 0.014 * v + 0.006 * cos(a * 10)
			var x := 0.142 + r + 0.029 * smoothstep(1.0, 3.0, t)
			var z := 0.107 + r + 0.024 * smoothstep(1.0, 2.0, t)
			return Vector3(x * sin(a), y, z * cos(a) + 0.039 + 0.010 * pow(cos(a), 13))
		_pattern.panel(_iron, 40, 4, plate)
		_trim(_brass, 40, plate, 0.0, 0.102)
	for side: float in [-1.0, 1.0]:
		for i in 2:
			var shoulder := func(u: float, v: float) -> Vector3:
				var a := u * PI
				var x := 0.115 + 0.068 * i + v * 0.090
				var y := 1.301 - 0.037 * i - 0.023 * v
				var r := 0.112 - 0.018 * i - 0.010 * v + 0.006 * cos(a * 6)
				return Vector3(side * x, y + sin(a) * r, 0.015 + r * cos(a))
			_pattern.panel(_iron, 20, 4, shoulder)
			_trim(_brass, 20, shoulder, 1.0, -0.12)
			_pattern.panel(_hide, 20, 2, func(u: float, v: float) -> Vector3:
				var inner := Vector3(side * (0.18 + i * 0.058), 1.30 - i * 0.044, 0.016)
				return shoulder.call(u, 1.0).lerp(inner, v * 0.64))
		for facing: float in [-1.0, 1.0]:
			var buckle := func(u: float, v: float) -> Vector3:
				var x := side * (0.118 - v * 0.044 + 0.032 * (u - 0.5))
				var z := 0.090 + 0.060 * sin(v * PI * 0.58) - 0.043 * pow(1.0 - v, 4)
				return Vector3(x, 1.381 - v * 0.20, 0.037 + facing * z)
			_pattern.panel(_hide, 3, 10, buckle)
			_trim(_brass, 3, buckle, 0.40, 0.11)


func _mantle() -> void:
	var back := func(p: Vector3) -> Vector3:
		return Vector3(clampf(p.x, -0.095, 0.095), p.y, -0.075)
	var cape := func(u: float, v: float) -> Vector3:
		var a := (u - 0.5) * 2.24
		var r := 0.100 + 0.098 * v + (0.008 + 0.018 * v) * sin(9.0 * a + v)
		var drop := 0.254 + 0.309 * cos(a) + 0.022 * cos(17.0 * a)
		return Vector3((r + 0.074) * sin(a), 1.321 - v * drop, 0.029 - r * cos(a) - 0.08 * v)
	_pattern.panel(_madder, 48, 10, cape, back)
	_trim(_bone, 48, cape, 1.0, -0.037, back)
	_trim(_hide, 48, cape, 0.872, 0.06, back)
	for i in 2:
		var roll := func(u: float, v: float) -> Vector3:
			var a := TAU * u
			var x := 0.083 + 0.193 * (1.0 - v) + 0.017 * i
			var r := 0.084 + 0.082 * (1.0 - v) + 0.006 * cos(12 * a) + 0.012 * i
			var fall := 0.135 + 0.065 * cos(a) * cos(a)
			var y := 1.398 - (1.0 - v) * fall + 0.018 * i + 0.037 * sin(a + 0.8) * (1.0 - v)
			return Vector3(sin(a) * x, y, 0.026 + cos(a) * r)
		_pattern.panel(_hide if i == 0 else _madder, 48, 6, roll)
		_trim(_brass if i == 0 else _bone, 48, roll, 0.0, 0.068)
		_trim(_hide, 48, roll, 1.0, -0.126)


## Folded bags end just below the knee. The chausses keep a long fitted
## lining with a stack of fluted guards over each knee.
func _legs(short: bool) -> void:
	_pattern.lining(_woad if short else _hide, func(p: Vector3) -> Vector3:
		var s := signf(p.x)
		var d := Vector3(p.x - s * (0.18 - p.y * 0.097), 0.0, p.z - 0.032)
		var r := 0.006 + 0.002 * cos(atan2(d.x, d.z) * 8 + p.y * 19)
		if short:
			r += 0.032 * sin(PI * clampf((p.y - 0.419) / 0.284, 0.0, 1.0))
		var flare := d.normalized() * r
		flare.x *= smoothstep(0.03, 0.10, absf(p.x))
		return p + flare * (1.0 - smoothstep(0.659, 0.77, p.y)),
		0.391 if short else -1.0)
	# A bound waist closes over the shirt edge and the fly.
	var band := func(u: float, v: float) -> Vector3:
		var a := u * TAU
		var r := 0.181 - 0.009 * v
		return Vector3(r * sin(a), 0.873 + v * 0.056, 0.023 + cos(a) * (r - 0.039))
	_pattern.panel(_hide, 40, 4, band)
	_trim(_brass, 40, band, 1.0, -0.13)
	_turn_waist(band)
	for side: float in [-1.0, 1.0]:
		var binding := func(u: float, v: float) -> Vector3:
			var a := u * TAU
			var h := 0.344 + 0.078 * v + 0.011 * cos(a)
			var r := 0.069 + 0.015 * v + 0.003 * sin(21.0 * v + 2.0 * a)
			if short:
				r += 0.008 + 0.008 * v
			return Vector3(0.151 * side + r * sin(a), h, 0.025 + cos(a) * (r + 0.016))
		_pattern.panel(_hide if short else _iron, 28, 8, binding)
		_trim(_brass, 28, binding, 0.0, 0.12)
		_trim(_bone if short else _brass, 28, binding, 1.0, -0.10)
		if short:
			continue
		var strap := func(u: float, v: float) -> Vector3:
			var a := TAU * u
			return Vector3(side * 0.124 + 0.090 * sin(a), 0.542 + 0.038 * v, 0.033 + 0.103 * cos(a))
		_pattern.panel(_hide, 24, 3, strap)
		_trim(_brass, 24, strap, 0.0, 0.18)
		for i in 4:
			var knee := func(u: float, v: float) -> Vector3:
				var a := (u - 0.5) * 3.78
				var t := i + v
				var ridge := pow(maxf(0.0, cos(a)), 12)
				var h := 0.396 + 0.057 * t - 0.036 * ridge + 0.016 * v
				var r := 0.103 - 0.010 * v + 0.005 * cos(a * 6)
				var x := side * (0.181 - 0.1 * h)
				return Vector3(x + r * sin(a), h, 0.036 + (r + 0.008) * cos(a))
			_pattern.panel(_iron, 20, 4, knee)
			_trim(_brass, 20, knee, 0.0, 0.14)


func _boots() -> void:
	_pattern.lining(_hide, Callable(), -1.0, 0.205)
	for side: float in [-1.0, 1.0]:
		var shell := func(u: float, v: float) -> Vector3:
			var a := u * TAU
			var peak := pow(maxf(0.0, cos(a)), 4) * v * v
			var h := 0.108 + 0.278 * v + 0.080 * peak
			var r := 0.056 + 0.029 * v + 0.006 * cos(8 * a) + 0.01 * pow(v, 7)
			var x := side * (0.19 - 0.10 * h)
			return Vector3(x + r * sin(a), h, 0.023 + cos(a) * (r + 0.011 + 0.017 * peak))
		_pattern.panel(_iron, 32, 9, shell)
		_trim(_brass, 32, shell, 0.0, 0.05)
		_trim(_hide, 32, shell, 0.13, 0.10)
		_trim(_hide, 32, shell, 0.60, 0.10)
		_trim(_bone, 32, shell, 1.0, -0.06)
		_pattern.panel(_hide, 32, 2, func(u: float, v: float) -> Vector3:
			return shell.call(u, 1.0).lerp(Vector3(side * 0.15, 0.324, 0.025), v * 0.35))
		for i in 3:
			var toe := func(u: float, v: float) -> Vector3:
				var a := u * PI
				var t := i + v
				var r := 0.054 + 0.004 * v
				var h := 0.078 - 0.014 * t + 0.008 * v
				return Vector3(0.192 * side + r * cos(a), 0.014 + h * sin(a), 0.091 + 0.043 * t)
			_pattern.panel(_iron, 14, 3, toe)
			_trim(_brass, 14, toe, 1.0, -0.16)


func _wrap(id: String) -> void:
	# A short fitted lining protects the split and stays between the legs
	# throughout a stride. Full trousers take its place when worn.
	_pattern.lining(_hide, func(p: Vector3) -> Vector3:
		p.y = clampf(p.y, 0.714, 0.928)
		return p, 0.713, 0.928)
	var strap := func(u: float, v: float) -> Vector3:
		var a := TAU * u
		var r := 0.207 - 0.028 * v
		return Vector3(r * sin(a), 0.857 + v * 0.074, 0.02 + (r - 0.037) * cos(a))
	_pattern.panel(_hide, 48, 3, strap)
	_trim(_brass, 48, strap, 1.0, -0.12)
	_turn_waist(strap)
	match id:
		"ferry_apron":
			_apron()
		"split_kilt":
			_kilt()
		"brass_tassets":
			_tassets()


func _apron() -> void:
	for facing: float in [1.0, -1.0]:
		var fall := func(u: float, v: float) -> Vector3:
			var across := u * 2.0 - 1.0
			var a := across * lerpf(1.11, 0.91, v)
			var r := 0.136 + 0.108 * v + 0.008 * sin(6 * a + 0.7 * v)
			var length := 0.294 + 0.074 * facing - 0.079 * pow(across, 4) + 0.014 * sin(12 * across)
			return Vector3((r + 0.036) * sin(a), 0.884 - length * v, 0.021 + facing * r * cos(a))
		_pattern.panel(_woad, 24, 10, fall)
		_trim(_bone, 24, fall, 1.0, -0.054)
		_trim(_hide, 24, fall, 0.84, 0.050)
		if facing > 0.0:
			# Pocket hangs on the front, below the belt.
			var pocket := func(u: float, v: float) -> Vector3:
				var p: Vector3 = fall.call(u * 0.48 + 0.26, 0.18 + v * 0.21)
				return p + Vector3.BACK * (0.006 + 0.018 * sin(u * PI) * (1 - v))
			_pattern.panel(_hide, 12, 4, pocket)
			_trim(_brass, 12, pocket, 0.0, 0.15)


func _kilt() -> void:
	# Two pleated aprons overlap at the side seams. The front is cut away
	# at the thigh, with an asymmetric slash opposite the deeper fold.
	for facing: float in [1.0, -1.0]:
		var pleats := func(u: float, v: float) -> Vector3:
			var a := lerpf(-1.77, 1.77, u)
			var r := 0.187 + 0.097 * v + (0.005 + 0.009 * v) * cos(a * 16)
			var length := 0.334 + 0.051 * sin(a * 2) + 0.013 * sin(11 * a)
			if facing > 0.0:
				length -= 0.149 * exp(-pow((a - 0.47) * 4.0, 2))
			return Vector3(r * sin(a), 0.878 - length * v, 0.019 + facing * (r - 0.043) * cos(a))
		_pattern.panel(_madder, 48, 9, pleats)
		_trim(_bone, 48, pleats, 1.0, -0.04)
		_trim(_hide, 48, pleats, 0.864, 0.058)


func _tassets() -> void:
	# Gaps between the metal leaves deliberately reveal the wrap or trousers.
	for i in 12:
		var leaf := func(u: float, v: float) -> Vector3:
			var a := (i + 0.5 + (u - 0.5) * (1.04 - v * 0.26)) * TAU / 12
			var r := 0.192 + 0.061 * v + sin(u * PI) * 0.012
			var length := 0.191 + 0.049 * (i % 2) + 0.045 * sin(u * PI)
			return Vector3(r * sin(a), 0.894 - length * v, 0.020 + (r - 0.044) * cos(a))
		_pattern.panel(_brass if i % 2 else _iron, 6, 6, leaf)
		_trim(_hide, 6, leaf, 0.0, 0.122)
		_trim(_brass, 6, leaf, 1.0, -0.076)


func _waist(id: String) -> void:
	var sash := id == "knot_sash"
	var plates := id == "plate_girdle"
	var belt := func(u: float, v: float) -> Vector3:
		var a := TAU * u
		var wrinkles := 0.006 * cos(17 * v + a * 2) if sash else 0.0
		var r := 0.193 + wrinkles - 0.021 * v
		var h := 0.881 + (0.125 if plates else 0.080) * v
		h += 0.016 * sin(a) if sash else -0.010 * cos(a)
		return Vector3(r * sin(a), h, 0.021 + (r - 0.034) * cos(a))
	_pattern.panel(_madder if sash else _hide, 44, 12, belt)
	_trim(_bone if sash else _brass, 44, belt, 1.0, -0.09)
	_trim(_brass, 44, belt, 0.0, 0.084)
	_turn_waist(belt)
	if plates:
		for i in 14:
			var plaque := func(u: float, v: float) -> Vector3:
				var a := (i + 0.95 * (u - 0.5)) / 14
				var p: Vector3 = belt.call(a, v)
				p.y -= 0.013 * sin(u * PI) * (1 - v)
				return p + Vector3(sin(TAU * a), 0.0, cos(TAU * a)) * (0.006 + 0.015 * sin(u * PI))
			_pattern.panel(_iron if i % 7 else _brass, 6, 4, plaque)
			_trim(_brass, 6, plaque, 0.0, 0.09)
	elif sash:
		for i in 2:
			var tail := func(u: float, v: float) -> Vector3:
				var a := -0.8 - v * (0.14 + 0.40 * i) + (u - 0.5) * 0.32
				var r := 0.194 + 0.116 * v + 0.010 * cos(7.0 * u + v)
				var length := 0.265 - 0.099 * i + 0.055 * u
				return Vector3(r * sin(a), 0.932 - length * v, 0.023 + (r - 0.034) * cos(a))
			_pattern.panel(_madder if i == 0 else _hide, 8, 8, tail)
			_trim(_bone, 8, tail, 1.0, -0.08)
		_pattern.panel(_brass, 12, 7, func(u: float, v: float) -> Vector3:
			var r := 0.046 * sin(PI * v)
			return Vector3(-0.141 + r * sin(u * TAU), 0.91 + 0.038 * cos(PI * v), 0.137 + r * cos(u * TAU)))
	else:
		for i in 5:
			var bag := func(u: float, v: float) -> Vector3:
				var a := [-1.34, 0.94, 1.49, 2.43, 3.61][i] as float
				var r := 0.001 + 0.049 * pow(sin(PI * v), 0.33)
				var angle := a + r * 5.0 * sin(TAU * u)
				var dist := 0.199 + r * cos(TAU * u) * 0.88
				var h := 0.947 - (0.148 - 0.029 * (i % 2)) * v
				return Vector3(dist * sin(angle), h, 0.021 + (dist - 0.036) * cos(angle))
			_pattern.panel(_hide, 16, 12, bag)
			_trim(_brass, 16, bag, 0.24, 0.095)
			_trim(_brass, 16, bag, 0.81, 0.08)
		var plate := func(u: float, v: float) -> Vector3:
			var a := (u - 0.5) * 0.126
			return belt.call(a, v) + Vector3.BACK * (0.005 + sin(u * PI) * 0.008)
		_pattern.panel(_brass, 12, 4, plate)
		_trim(_iron, 12, plate, 0.4, 0.2)


func _turn_waist(shape: Callable) -> void:
	_pattern.panel(_hide, 48, 3, func(u: float, v: float) -> Vector3:
		var p: Vector3 = shape.call(u, 1.0)
		return p.lerp(Vector3(0, p.y - 0.025, 0.028), 0.38 * v))


## Take the same cuts as the original garment layers, on private derivatives.
## Reuse the kit's no-gap allowance. The wrap is never removed from the kit.
static func overlap(meshes: Dictionary, body: MeshInstance3D) -> void:
	var pants := _first(meshes, TROUSERS)
	var shirt := _first(meshes, JACKETS)
	var wrap := _first(meshes, WRAPS)
	if wrap != null:
		meshes["loincloth_ragged"].visible = false
		if pants != null or "pants_wool" in meshes:
			var source := wrap.mesh as ArrayMesh
			if source not in _unlined:
				var outer := source.duplicate() as ArrayMesh
				outer.surface_remove(0)
				_unlined[source] = outer
			GarmentLayers._swap(wrap, _unlined[source])
	if pants != null:
		meshes["loincloth_ragged"].visible = false
		if "boots_worn" in meshes and "fen_breeches" not in meshes:
			_cut(meshes["boots_worn"], "under_shards", func(p: Vector3) -> bool: return p.y > 0.086)
	if pants != null or shirt != null:
		if pants == null:
			pants = meshes.get("pants_wool")
		if shirt == null:
			shirt = meshes.get("shirt_ragged")
		if pants != null and shirt != null:
			_cut(pants, "under_coat", func(p: Vector3) -> bool: return p.y > 0.930)
			_cut(body, "under_waist", func(p: Vector3) -> bool:
				return p.y > GarmentLayers.WAIST_FROM and p.y < GarmentLayers.WAIST_TO and absf(p.x) < GarmentLayers.WAIST_HALF_WIDTH)
	if "rime_greaves" in meshes:
		var legs := _first(meshes, ["pants_wool", "shard_chausses"])
		if legs != null:
			_cut(legs, "inside_boot", func(p: Vector3) -> bool: return p.y < 0.340)


static func _first(meshes: Dictionary, names: Array) -> MeshInstance3D:
	for id: String in names:
		if id in meshes:
			return meshes[id]
	return null


static var _cuts := {}
static var _unlined := {}


static func _cut(garment: MeshInstance3D, kind: String, covered: Callable) -> void:
	var source := garment.mesh as ArrayMesh
	if source not in _cuts:
		_cuts[source] = {}
	if kind not in _cuts[source]:
		var cut := GarmentLayers.without(source, covered)
		for i in cut.get_surface_count():
			# Empty indices select a triangle list, not an empty surface.
			if cut.surface_get_array_index_len(i) == 0:
				push_error("No triangles left after fitting %s to %s" % [kind, garment.name])
				return
		_cuts[source][kind] = cut
	GarmentLayers._swap(garment, _cuts[source][kind])
