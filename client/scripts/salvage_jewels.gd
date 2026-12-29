class_name SalvageJewels
extends RefCounted
## Salvaged metalwork set against the kit's skin (#1985). Local x goes around a
## band, y towards the shoulder or chin, z out through its setting. Measurements
## for the three sections are taken from the unmorphed kit, in metres.

const BRASS := Color("eeb461")
const BRONZE := Color("ac5f37")
const SCALE := Color("453633")
const IRON := Color("637783")
const SILVER := Color("cadddc")
const IVORY := Color("f5dba4")
const TEAL := Color("38b9b8")
const GARNET := Color("ed563a")
const CORD := Color("5f2e21")


## Look towards the decorated side, including on the far arm.
static func view_from(piece_name: String) -> Vector3:
	if piece_name.ends_with("_l") or piece_name.ends_with("_r"):
		return Vector3(0.55 if piece_name.ends_with("_l") else -0.55, 1.12, -0.07)
	if piece_name.ends_with("_1") or piece_name.ends_with("_2"):
		return Vector3(0.7 if piece_name.ends_with("_1") else -0.7, 0.8, 1.0)
	return Vector3(0.35, 0.64, 1.0)


static func build(piece_name: String) -> MeshInstance3D:
	var band: JewelBand
	if piece_name.ends_with("_l") or piece_name.ends_with("_r"):
		var side := 1.0 if piece_name.ends_with("_l") else -1.0
		band = JewelBand.new(Vector3(0.503 * side, 0.939, 0.249),
			Vector3(-0.009 * side, 0.024, -0.014), Vector3(side, 0.25, 0.25), 0.025)
		_ring(band, piece_name.left(-2))
	elif piece_name.ends_with("_1") or piece_name.ends_with("_2"):
		var side := 1.0 if piece_name.ends_with("_1") else -1.0
		band = JewelBand.new(Vector3(0.279 * side, 1.197, 0.020),
			Vector3(-0.16 * side, 0.18, 0), Vector3(side, 0.8, 1), 0.093)
		_armlet(band, piece_name.left(-2))
	else:
		band = JewelBand.new(Vector3(0, 1.414, 0.021),
			Vector3(0, 1, 0.26), Vector3.BACK, 0.104)
		_neck(band, piece_name)
	var metal := WardrobeGear.material(Color.WHITE, 0.43, 0.43, 0.42)
	metal.set_shader_parameter("use_dye", true)
	return band.instance(metal)


static func _ring(ring: JewelBand, design: String) -> void:
	match design:
		"slag_signet":
			ring.band(BRONZE, 1, 0, 4, 1.6)
			for side in [-1, 1]:
				ring.band(BRASS, 1.6, side * 3, 0.7, 0.7)
				ring.boss(side * 6, BRASS, Vector3(0, 0, 2), Vector3(2, 2, 1))
			ring.boss(0, BRASS, Vector3(0, 0, 4), Vector3(11, 12, 4), 6)
			ring.boss(0, SCALE, Vector3(0, 0, 7), Vector3(9, 10, 2), 6)
			ring.boss(0, GARNET, Vector3(0, 0, 9), Vector3(7, 8, 3.5), 6)
		"thorn_band":
			ring.band(IRON, 1.4, 2, 2.5, 1.6)
			ring.band(BRONZE, 1.4, -2, 2.5, 1.6)
			for i in [-4, 0, 4]:
				ring.turn(i, IVORY, Vector3(0, 0, 2), [
					Vector2(0, -1), Vector2(3.6, 0.5), Vector2(3.9, 4), Vector2(0, 19 - abs(i)),
				], 6, Basis(Vector3.UP, i * -0.018) * Basis(Vector3.RIGHT, 0.16))
				ring.boss(i, BRASS, Vector3(0, 0, 4), Vector3(4.5, 4.5, 1))
		"moon_loop":
			ring.band(SILVER, 1.0, 0, 2.4, 1.8)
			for station in [-4, 4]:
				ring.boss(station, BRASS, Vector3(0, 0, 3.5), Vector3(2.6, 2.8, 4.5))
			ring.turn(0, SILVER, Vector3(0, 0, 5), [
				Vector2(7, -2), Vector2(11, -2), Vector2(12, 0), Vector2(10, 4),
				Vector2(7, 3), Vector2(6, 1),
			], 20, Basis.IDENTITY, Vector2(0.82, 1.35))
			ring.boss(0, TEAL, Vector3(0, -11, 8), Vector3(4.8, 5, 4), 6)


static func _neck(neck: JewelBand, design: String) -> void:
	match design:
		"kiln_torc":
			neck.band(SCALE, 3, 0, 4, 4)
			neck.band(BRONZE, 5, 0, 9, 8, 2, 39)
			neck.band(BRASS, 12, 0, 1.8, 2, 2, 39, 3)
			for station in [-2, 2]:
				neck.boss(station, BRASS, Vector3(0, 0, 10), Vector3(16, 16, 13))
				neck.boss(station, SCALE, Vector3(0, 0, 20), Vector3(12, 12, 5))
				neck.boss(station, GARNET, Vector3(0, 0, 24), Vector3(9, 9, 6), 6)
		"shard_collar":
			neck.band(IRON, 4, 0, 14, 8)
			for side in [-1, 1]:
				neck.band(SILVER, 9, side * 9, 2, 2)
			for i in range(-8, 9, 2):
				var length := 33.0 - absf(i) * 2.7
				# The sternum slopes outwards below the throat.
				var middle := Vector3(0, -length * 0.60, 12 + length * 0.35)
				neck.boss(i, IVORY, middle, Vector3(11, length, 5), 4, 0, -0.53)
				neck.boss(i, BRONZE, Vector3(0, 0, 17), Vector3(6, 6, 2))
		"tide_chain":
			neck.band(SCALE, 3, 0, 2, 3)
			for i in 40:
				var bead := SILVER if i % 4 else TEAL
				neck.boss(i, bead, Vector3(0, 0, 5), Vector3(4.5, 5.5, 5))
			neck.boss(0, BRASS, Vector3(0, -8, 12), Vector3(9, 14, 5), 8, 0, -0.48)
			neck.turn(0, BRASS, Vector3(0, -34, 26), [
				Vector2(15, -3), Vector2(22, -4), Vector2(25, 0),
				Vector2(21, 5), Vector2(15, 4),
			], 8, Basis(Vector3.RIGHT, -0.48), Vector2(0.85, 1.18))
			neck.boss(0, TEAL, Vector3(0, -34, 29), Vector3(12, 24, 8), 4, 0, -0.48)


static func _armlet(arm: JewelBand, design: String) -> void:
	arm.band(CORD, 3, 0, 10, 5)
	for side in [-1, 1]:
		arm.band(BRONZE, 6, side * 7, 2, 2)
	for station in range(5, 36, 5):
		arm.boss(station, BRASS, Vector3(0, 0, 8), Vector3(3.5, 3.5, 2))
	match design:
		"sun_dial":
			arm.boss(0, SCALE, Vector3(0, 0, 11), Vector3(41, 41, 6), 16)
			for i in 8:
				var angle := i * TAU / 8
				var spoke := Vector3(-sin(angle), cos(angle), 0)
				var length := 21 if i % 2 == 0 else 13
				arm.boss(0, BRASS, spoke * 34 + Vector3(0, 0, 16), Vector3(11, length, 4), 4, angle)
			arm.boss(0, BRONZE, Vector3(0, 0, 18), Vector3(29, 29, 5), 12)
			arm.boss(0, BRASS, Vector3(0, 0, 22), Vector3(24, 24, 6), 12)
			arm.boss(0, TEAL, Vector3(0, 0, 26), Vector3(17, 17, 10), 8)
		"rift_bell":
			arm.boss(0, SILVER, Vector3(0, 5, 13), Vector3(14, 16, 9))
			arm.turn(0, BRONZE, Vector3(0, -22, 27), [
				Vector2(0, -20), Vector2(13, -16), Vector2(18, -4), Vector2(20, 13),
				Vector2(29, 25), Vector2(29, 29), Vector2(24, 28), Vector2(0, -5),
			], 12, Basis(Vector3.RIGHT, 1.57), Vector2(1, 0.74))
			for y in [-22, -46]:
				var rim := 20 if y == -22 else 29
				arm.boss(0, BRASS, Vector3(0, y, 27), Vector3(rim, 3, rim * 0.76), 12)
			arm.boss(0, GARNET, Vector3(0, -54, 27), Vector3(9, 13, 9))
		"fang_fan":
			for i in range(-2, 3):
				var splay := i * 0.41
				var axis := Basis(Vector3.BACK, splay) * Basis(Vector3.RIGHT, 1.18)
				arm.turn(0, IVORY, Vector3(i * 6, 0, 14), [
					Vector2(0, -10), Vector2(9, -5), Vector2(11, 10),
					Vector2(8, 29 - abs(i) * 4), Vector2(0, 74 - abs(i) * 13),
				], 7, axis)
			arm.boss(0, BRONZE, Vector3(0, 0, 22), Vector3(29, 17, 6), 6)
			arm.boss(0, GARNET, Vector3(0, 0, 29), Vector3(11, 12, 6), 4)
