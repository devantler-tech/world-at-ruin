extends MeshInstance3D
## Finishes for the four saved starter pieces. Bind the open edges and
## the joins where the kit splits its UVs. No baked vertex, weight or
## morph delta changes. The fitted and unworn forms share these maps.

## Grain contrasts the yarns. Depth controls how much of the original
## dye shows through the wear, keeping the footwear dark under wrapped light.
const CUTS := {
	"shirt_ragged": {"size": Vector2i(384, 624), "grain": 0.064, "depth": 1.0, "relief": 0.75},
	"pants_wool": {"size": Vector2i(320, 320), "grain": 0.38, "depth": 0.9, "relief": 1.14},
	"shoes_cloth": {"size": Vector2i(192, 192), "grain": 0.125, "depth": 0.69, "relief": 1.14},
	"boots_worn": {"size": Vector2i(192, 256), "grain": 0.125, "depth": 0.9, "relief": 0.91},
}
## How far the shirt's folded hem stands off the waistband, in metres.
const HEM_LIFT := 0.007


static func cut(id: String, source: ArrayMesh, leather: StandardMaterial3D = null) -> ArrayMesh:
	var copy := source.duplicate() as ArrayMesh
	var material := source.surface_get_material(0).duplicate() as StandardMaterial3D
	material.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	var arrays := source.surface_get_arrays(0)
	if id == "shirt_ragged":
		# The shirt occupies the left 56.4% of its chart. Use the spare
		# resolution for the neck binding. The outer shell clears the waist.
		material.uv1_scale.x = 1.7
	if id == "boots_worn":
		# The baked boot puts much of its shaft and toe onto a single
		# texel. Open the leather out around the calf in the rest pose.
		var uv := PackedVector2Array()
		for p: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			var side := absf(absf(p.x) - 0.164)
			var angle := atan2(side, p.z - 0.012) / PI
			var foot := (0.25 - p.z + side * 0.42) * 2.45
			var u := lerpf(foot, angle, smoothstep(0.055, 0.17, p.y))
			uv.append(Vector2(u, (0.38 - p.y) * 2.5))
		arrays[Mesh.ARRAY_TEX_UV] = uv
		copy.clear_surfaces()
		var targets := source.surface_get_blend_shape_arrays(0)
		copy.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, targets)
		copy.surface_set_name(0, source.surface_get_name(0))
	if leather != null:
		material = leather
	else:
		_dye(id, material, arrays)
	if id == "shirt_ragged":
		_fold_hem(copy, arrays)
		copy.set_meta("shirt_pattern", source)
		copy.set_meta("kit_vertex_count", source.surface_get_array_len(0))
	copy.surface_set_material(0, material)
	return copy


## Keep the shoulder seam seated. Turn just the bottom row out over
## the waistband. It joins the shirt's own surface after the kit's points,
## because a visitor in the world draws no more than five surfaces. Both
## layers move with the very same morphs and bones.
static func _fold_hem(copy: ArrayMesh, arrays: Array) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var hem := PackedInt32Array()
	var anchors := PackedInt32Array()
	var remap: Dictionary[int, int] = {}
	for i in range(0, index.size(), 3):
		var lowest := minf(points[index[i]].y, minf(points[index[i + 1]].y, points[index[i + 2]].y))
		if lowest < 0.944:
			for corner in 3:
				var vertex := index[i + corner]
				if not remap.has(vertex):
					remap[vertex] = points.size() + anchors.size()
					anchors.append(vertex)
				hem.append(remap[vertex])
	var lift := PackedVector3Array()
	for i in anchors:
		lift.append(normals[i] * HEM_LIFT)
	var none := PackedVector3Array()
	none.resize(lift.size())
	var normalized := copy.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED
	var morphs := copy.surface_get_blend_shape_arrays(0)
	_repeat(arrays, anchors, lift)
	for morph: Array in morphs:
		_repeat(morph, anchors, lift if normalized else none)
	arrays[Mesh.ARRAY_INDEX] = index + hem
	var coarser := distance_indices(copy, hem)
	var label := copy.surface_get_name(0)
	var flags := copy.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
	copy.clear_surfaces()
	copy.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, morphs, coarser, flags)
	copy.surface_set_name(0, label)


## Preserve the original reductions of surface zero when extending a mesh.
## Only the shirt adds its hem indices to each distance.
static func distance_indices(mesh: ArrayMesh, hem := PackedInt32Array()) -> Dictionary:
	var kit := RenderingServer.mesh_get_surface(mesh.get_rid(), 0)
	var wide: bool = kit.index_data.size() == kit.index_count * 4
	var levels := {}
	for level: Dictionary in kit.get("lods", []):
		var bytes: PackedByteArray = level.index_data
		var list := bytes.to_int32_array() if wide else PackedInt32Array()
		if not wide:
			for at in range(0, bytes.size(), 2):
				list.append(bytes.decode_u16(at))
		levels[level.edge_length] = list + hem
	return levels


## Add the anchors once more to each channel, including four-component
## tangents, moved by `lift`. The kit's own points keep their places.
static func _repeat(surface: Array, anchors: PackedInt32Array, lift: PackedVector3Array) -> void:
	var total: int = surface[Mesh.ARRAY_VERTEX].size()
	for slot in Mesh.ARRAY_INDEX:
		var channel = surface[slot]
		if channel == null:
			continue
		var stride := int(channel.size() / total)
		for i in anchors:
			for k in stride:
				channel.append(channel[i * stride + k])
		if slot == Mesh.ARRAY_VERTEX:
			for i in lift.size():
				channel[total + i] += lift[i]
		surface[slot] = channel


## Distance in texels to the nearest sewn line, including openings.
## Ignore the inner triangulation. Draw only into a narrow band.
static func _joins(arrays: Array, size: Vector2i, scale: float) -> PackedFloat32Array:
	var edges := {}
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in range(0, index.size(), 3):
		for corner in 3:
			var a := index[i + corner]
			var b := index[i + (corner + 1) % 3]
			var pair := Vector2i(mini(a, b), maxi(a, b))
			if not edges.erase(pair):
				edges[pair] = true
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var map := PackedFloat32Array()
	map.resize(size.x * size.y)
	map.fill(225.0)
	var px := Vector2(size.x * scale, size.y)
	for edge: Vector2i in edges:
		var start := uv[edge.x] * px
		var end := uv[edge.y] * px
		var low := Vector2i(start.min(end) - Vector2.ONE * 12).max(Vector2i.ZERO)
		var high := Vector2i(start.max(end) + Vector2.ONE * 13).min(size)
		for y in range(low.y, high.y):
			for x in range(low.x, high.x):
				var at := Vector2(x + 0.5, y + 0.5)
				var d := at.distance_squared_to(Geometry2D.get_closest_point_to_segment(at, start, end))
				var pos := y * size.x + x
				map[pos] = minf(map[pos], d)
	return map


static func _dye(id: String, material: StandardMaterial3D, arrays: Array) -> void:
	var size: Vector2i = CUTS[id].size
	var grain: float = CUTS[id].grain
	var depth: float = CUTS[id].depth
	var dye := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGB8)
	var height := Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
	var finish := Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
	var noise := FastNoiseLite.new()
	noise.seed = 1985
	noise.frequency = 0.036
	var boot := id == "boots_worn"
	var shirt := id == "shirt_ragged"
	var wool := id == "pants_wool"
	var joins := PackedFloat32Array() if boot else _joins(arrays, size, material.uv1_scale.x)
	var binding := 5.2 if shirt else 3.2
	var fibre := 0.085 if shirt or boot else 0.165
	var crease := 0.26 if shirt else 0.35
	for y in size.y:
		for x in size.x:
			var u := (x + 0.5) / size.x
			var v := (y + 0.5) / size.y
			var stain := noise.get_noise_2d(x, y)
			var grit := noise.get_noise_2d(x * 13, y * 13)
			var seam := 12.0 if boot else sqrt(joins[y * size.x + x])
			if shirt:
				seam /= 1.5
			var fold := 0.0
			var patch := 0.0
			var mend := 0.0
			var salt := 0.0
			if shirt:
				var chest := v > 0.49
				var side := u - (0.48 if chest else 0.45)
				var h := (1.0 - v if chest else v)
				var sag := h - 0.51 * side * side + side * 0.083 + stain * 0.006
				fold = _fold(sag - 0.123) + 0.68 * _fold(sag - 0.062 + side * 0.125)
				fold += _fold(sag - 0.225 + side * 0.29) * smoothstep(0.03, 0.24, side)
				fold += _fold(h - 0.365 + absf(side) * 0.45) * smoothstep(0.12, 0.32, absf(side))
				salt = 1.0 - smoothstep(0.01, 0.135, h)
				if chest:
					# A split below the ribs pulled together with cross stitches.
					var split := absf(h - 0.084 - side * 0.31 + stain * 0.004)
					var length := 1.0 - smoothstep(0.040, 0.068, absf(side - 0.159))
					mend = smoothstep(0.36, 0.92, cos(side * 362.0 - h * 64.0 + stain)) * length
					mend *= 1.0 - smoothstep(0.01, 0.018, split)
					patch = length * (1.0 - smoothstep(0.001, 0.008, split))
					fold -= patch * 0.64
			elif wool:
				# The legs fan diagonally away from the waistband.
				var side := absf(v - 0.554)
				var front := u > 0.338 + side * 0.659
				var t := u + side * 0.53 - (0.395 if front else 0.0)
				var knee := t - 0.425 + 0.021 * stain
				var cross := side - 0.56 * u + (0.192 if front else -0.035)
				fold = _fold(knee + cross * 0.34) + _fold(knee - 0.072 + 0.055 * side)
				fold += _fold(t - 0.664 - 0.07 * side) + _fold(t - 0.575 - 0.25 * cross)
				if front and v > 0.58:
					var edge := maxf(absf(knee - 0.015) - 0.081, absf(cross) - 0.077) + 0.011 * grit
					patch = 1.0 - smoothstep(-0.003, 0.005, edge)
					mend = 1.0 - smoothstep(0.002, 0.011, absf(edge))
					mend *= smoothstep(-0.1, 0.45, cos((u - v) * 245.0))
				salt = smoothstep(0.58, 0.78, t)
			elif boot:
				var h := 0.38 - 0.4 * v
				var edge := minf(absf(h - 0.292), absf(h - 0.347))
				var line := minf(edge, absf(h - 0.015))
				seam = minf(line * 640.0, absf(u - 0.46) * 192.0)
				patch = smoothstep(0.29, 0.294, h) + 1.0 - smoothstep(0.013, 0.017, h)
				var bend := h + 0.016 * cos(u * 6.0) + 0.003 * stain
				fold = _fold(bend - 0.10) + _fold(bend - 0.13) + 0.6 * _fold(bend - 0.187 + 0.04 * u)
				salt = 1.0 - smoothstep(0.04, 0.22, u)
			else:
				# A double fold and a line of stitching across each reinforced toe.
				var toe := v - 0.862 + (u - 0.42) * 0.54 + 0.007 * stain
				fold = 0.55 * (_fold(toe - 0.027) + _fold(toe + 0.017))
				if u < 0.56:
					seam = minf(seam, absf(toe * size.y))
				salt = smoothstep(0.74, 0.99, v)
			# Ragged, rubbed ends at the waist and cuffs.
			var fray := (0.08 + 2.0 * salt) * grit if shirt else 0.0
			seam += 0.41 * grit + 0.76 * stain + 2.0 * fray
			var welt := 1.0 - smoothstep(binding - 0.6, binding + 0.6, seam)
			var trim := 1.0 - smoothstep(0.3, 1.35, absf(seam - binding))
			var thread := 1.0 - smoothstep(0.3, 1.24, absf(seam - binding + 1.9))
			thread *= smoothstep(-0.48, 0.11, cos((x + y) * (0.9 if shirt else 1.37) + 1.4 * stain))
			thread = maxf(thread, mend)
			var yarn := grit
			if not boot:
				var skew := stain * 2.8 + grit * 0.4 if wool else stain
				yarn = 0.58 * sin(2.16 * x + 0.43 * y + skew) * sin(1.97 * y) + grit * 0.42
			if wool:
				yarn += 0.45 * grit
			var base := 0.83 + stain * 0.187 + grit * 0.082 + yarn * grain + salt * 0.13
			var brightness := base * depth * (1.0 - 0.25 * patch + crease * fold)
			var colour := Color(brightness, brightness, brightness)
			colour = colour.lerp(Color(0.57, 0.42, 0.29) * (1.0 + stain * 0.48), welt * 0.87)
			colour = colour.lerp(Color(0.4, 0.25, 0.14), trim * 0.8)
			dye.set_pixel(x, y, colour.lerp(Color(1.0, 0.96, 0.82), thread))
			var lift := 0.46 + fibre * yarn + 0.35 * fold + 0.13 * welt - 0.22 * trim + 0.22 * thread
			height.set_pixel(x, y, Color(lift, 0, 0))
			var rough := (0.66 if boot else 0.885) + 0.13 * stain + 0.065 * grit - 0.12 * welt
			finish.set_pixel(x, y, Color(rough, 0, 0))
	height.bump_map_to_normal_map(1.24)
	dye.generate_mipmaps()
	height.generate_mipmaps(true)
	height.convert(Image.FORMAT_RG8)
	finish.generate_mipmaps()
	material.albedo_texture = ImageTexture.create_from_image(dye)
	material.normal_texture = ImageTexture.create_from_image(height)
	material.normal_enabled = true
	material.normal_scale = CUTS[id].relief
	material.roughness_texture = ImageTexture.create_from_image(finish)
	material.roughness = 0.88 if wool else 1.0
	material.texture_repeat = false


## A shallow compression fold has a narrow valley and broader raised lip.
static func _fold(distance: float) -> float:
	var lip := 1.0 - smoothstep(0.0, 0.018, absf(distance - 0.011))
	var valley := 1.0 - smoothstep(0.0, 0.009, absf(distance))
	return lip * 0.61 - valley


## Keep the unextended fit for the historical recipe reader. Only the
## worn mesh needs the 7 mm fold. Export the shared derivative so a
## packed visitor has the very same shirt when it enters the world.
@export_storage var folded: ArrayMesh


func _ready() -> void:
	var piece := String(name).trim_prefix(CharacterFactory.EQUIP_PREFIX)
	if folded != null:
		GarmentLayers._swap(self, folded)
	GarmentFit.wear(get_parent(), piece, self)
	if piece == "shirt_ragged" or piece == "boots_worn":
		Tailoring.wear(piece, self)
