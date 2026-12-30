extends "res://tests/boolean_verdict.gd"
## Inspect the actual material even in CI. With a display, isolate the lashes
## and iris independently, so a dark pupil or a fixed crease cannot pass.

var _portrait := WardrobePortrait.new()


func _ready() -> void:
	add_child(_portrait)
	_portrait.size = Vector2(512, 384)
	_portrait.setup()
	var shared: ShaderMaterial
	for look in CharacterCreator.PRESETS:
		_portrait.dress(CharacterFactory.load_recipe(ArchetypePortrait.recipe_path(look)), {})
		var face := CharacterFactory.find_skinned_mesh(_portrait._rig)
		var material := face.get_active_material(1) as ShaderMaterial
		_check(face.mesh.get_surface_count() == 2 and material != null and material.next_pass == null,
			true, "lashes must share the eyes' single pass")
		if _failed:
			return
		if shared == null:
			shared = material
			_chart(material.get_shader_parameter("lashes"))
		_check(material == shared, true, "separate lash material for " + look)
		if _failed:
			return
		if DisplayServer.get_name() != "headless":
			await _blink(face, material.duplicate())
			if _failed:
				return
	print("TEST PASS — one shared lash chart, tapered strands rooted in the upper lid")
	get_tree().quit()


## A root can spread into a few finer tips. Allow a sweep of two texels
## between rows, but never a gap above a visible strand.
func _chart(lashes: Texture2D) -> void:
	if lashes == null:
		_fail("missing lash texture on the mounted eyes")
		return
	var ink := lashes.get_image()
	_check(ink.has_mipmaps(), true, "lashes have no distance filtering")
	var width := ink.get_width()
	var height := ink.get_height()
	var roots := 0
	var tips := 0
	var strands := 0
	for y in height:
		var gap := true
		for x in width:
			var filled := ink.get_pixel(x, y).r > 0.25
			if not filled:
				gap = true
				continue
			if y == 0:
				roots += 1
			else:
				var held := false
				for i in range(maxi(0, x - 2), mini(width, x + 3)):
					held = held or ink.get_pixel(i, y - 1).r > 0.05
				_check(held, true, "floating lash at %d,%d" % [x, y])
			if y == (height >> 1):
				tips += 1
				strands += int(gap)
			gap = false
	_check(roots > tips and strands >= 6, true, "solid stripe or missing tapered hairs")


## Freeze gaze and breathing. On a private copy, remove the hair mask,
## then whiten the iris to reveal exactly where the exposed eye begins.
func _blink(face: MeshInstance3D, material: ShaderMaterial) -> void:
	_portrait._idle.set_process(false)
	_portrait._idle.synchronize_to(1.0)
	var motion := _portrait._body.get_node("EyeMotion") as EyeMotion
	motion.set_process(false)
	_portrait._pose(_portrait._joint("head") + _portrait._face_shift() + Vector3(0, 0.038, 0.08), 0.145, 0)
	face.set_surface_override_material(1, material)
	var lashes: Texture2D = material.get_shader_parameter("lashes")
	var iris: Texture2D = material.get_shader_parameter("iris")
	var previous := Vector2.ZERO
	for closed in [0.0, 0.5, 1.0]:
		face.set_instance_shader_parameter("eye_pose", Vector3(0, 0, lerpf(motion.resting_lid, 1.0, closed)))
		material.set_shader_parameter("lashes", lashes)
		material.set_shader_parameter("iris", iris)
		var normal := await _frame()
		material.set_shader_parameter("lashes", _flat(Color.BLACK))
		var bare := await _frame()
		material.set_shader_parameter("iris", _flat(Color.WHITE))
		var pale := await _frame()
		for side in 2:
			var row := _edge(normal, bare, pale, 176 if side == 0 else 330, closed == 1.0)
			_check(row > previous[side] + 2.0, true, "lash did not descend with lid")
			previous[side] = row
			if _failed:
				return
	await _profiles(face, material, motion.resting_lid)


## At 78 degrees the rim of a recessed socket hides much of the opening.
## Count pixels that still respond to the iris in the 512 × 384 close-up.
func _profiles(face: MeshInstance3D, material: ShaderMaterial, rest: float) -> void:
	# Isolate the opening from the overhanging tips.
	material.set_shader_parameter("lashes", _flat(Color.BLACK))
	face.set_instance_shader_parameter("eye_pose", Vector3(0, 0, rest))
	var aim := _portrait._joint("head") + _portrait._face_shift() + Vector3(0, 0.038, 0.119)
	for yaw in [-78, 78]:
		_portrait._pose(aim, 0.090, deg_to_rad(yaw))
		material.set_shader_parameter("iris", _flat(Color.BLACK))
		var dark := await _frame()
		material.set_shader_parameter("iris", _flat(Color.WHITE))
		var pale := await _frame()
		var start := 60 if yaw < 0 else 372
		var area := 0
		for x in range(start, start + 80):
			for y in range(90, 280):
				area += int(pale.get_pixel(x, y).r - dark.get_pixel(x, y).r > 0.15)
		print("PROFILE ", yaw, " degrees, ", area, " exposed pixels")
		_check(area >= 512, true, "recessed eye at %d degrees (%d pixels)" % [yaw, area])
		if _failed:
			return


func _flat(colour: Color) -> Texture2D:
	var texture := Image.create(4, 4, false, Image.FORMAT_RGB8)
	texture.fill(colour)
	texture.generate_mipmaps()
	return ImageTexture.create_from_image(texture)


func _frame() -> Image:
	_portrait._redraw(3)
	for i in 3:
		await RenderingServer.frame_post_draw
	return _portrait._studio.get_texture().get_image()


## Scan the middle of each socket in the fixed frontal close-up. The
## red channel separates the brown iris from the dark fibres. At least eight
## of the columns should show fibres touching the opening within two pixels.
func _edge(normal: Image, bare: Image, pale: Image, centre: int, shut: bool) -> float:
	var total := 0
	var pixels := 0
	var attached := 0
	var visible := 0
	for x in range(centre - 22, centre + 22):
		var top := -1
		var meets := false
		for y in range(170, 241):
			var base := bare.get_pixel(x, y).r
			if top < 0 and pale.get_pixel(x, y).r - base > 0.15:
				top = y
				visible += 1
			if base - normal.get_pixel(x, y).r > 0.025:
				total += y
				pixels += 1
				meets = meets or (top >= 0 and y - top <= 2)
		attached += int(meets)
	if shut:
		_check(visible == 0, true, "iris visible during full blink")
	else:
		_check(attached >= 8, true, "missing or detached lashes")
	return float(total) / maxi(1, pixels)
