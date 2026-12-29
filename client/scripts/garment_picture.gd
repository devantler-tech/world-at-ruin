class_name GarmentPicture
extends SubViewport
## One garment photographed on its own, so a player picks clothing by its look
## and not only by its name (#227).
##
## Drawn from the garment's own model each time the creator opens, in the same
## light as the archetype portraits. It is never a committed image, so it cannot
## show an older garment than the one the player puts on.
##
## Nobody wears the garment here: no body is built, so a picture costs one mesh.

const PIXELS := Vector2i(112, 112)
## Space left around the garment, as a share of its size.
const MARGIN := 1.12
const FILL := 1.4
## A mesh with nothing this close to the body's middle is a pair, such as shoes.
const PAIR_GAP := 0.02
## The three-quarter view the portraits use.
const VIEW_FROM := Vector3(0.42, 0.22, 1.0)

var piece_name := ""
var is_taken := false


func setup(p_piece_name: String) -> void:
	piece_name = p_piece_name
	size = PIXELS
	own_world_3d = true
	transparent_bg = true
	msaa_3d = MSAA_4X
	render_target_update_mode = UPDATE_DISABLED
	ArchetypePortrait.light_studio(self)
	# Straight from the front: dark leather must still read at menu size.
	var fill := DirectionalLight3D.new()
	fill.light_energy = FILL
	add_child(fill)


## Puts the garment in front of the camera and draws it. False when the kit has
## no model for it, which leaves the choice with its name alone.
func take() -> bool:
	if is_taken:
		return garment() != null
	is_taken = true
	var mesh := CharacterFactory.garment_mesh(piece_name)
	if mesh == null:
		return false
	mesh.name = "Garment"
	# Isolated pictures always render at rest. The helm, gloves and
	# goggles would otherwise keep all body morphs just for icons. The
	# full boot shafts also outlive their wearers unless the image lets go.
	if piece_name in CharacterFactory.WORN_SURFACES or piece_name == "boots_worn":
		var rest := ArrayMesh.new()
		for i in mesh.mesh.get_surface_count():
			var geometry := mesh.mesh.surface_get_arrays(i)
			geometry[Mesh.ARRAY_WEIGHTS] = null
			geometry[Mesh.ARRAY_BONES] = null
			rest.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, geometry)
			rest.surface_set_material(i, mesh.get_active_material(i))
		mesh.skin = null
		mesh.mesh = rest
	# A shared mesh may already be on the moving model. Use its rest bounds
	# here, or the renderer can cull small details such as finger rings.
	mesh.custom_aabb = mesh.mesh.get_aabb().grow(0.02)
	add_child(mesh)
	_frame(_shown_points(mesh.mesh))
	# Nothing here moves or is still being fitted, so one drawing is the picture.
	render_target_update_mode = UPDATE_ONCE
	return true


func garment() -> MeshInstance3D:
	return get_node_or_null("Garment") as MeshInstance3D


## The points the picture must hold: the whole garment, or one of a pair, since
## two shoes a stride apart would each be too small to recognise.
func _shown_points(mesh: Mesh) -> PackedVector3Array:
	var all := PackedVector3Array()
	var one_side := PackedVector3Array()
	var is_pair := true
	for surface in mesh.get_surface_count():
		for point: Vector3 in mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
			all.append(point)
			if absf(point.x) < PAIR_GAP:
				is_pair = false
			elif point.x > 0.0:
				one_side.append(point)
	return one_side if is_pair and not one_side.is_empty() else all


func _frame(points: PackedVector3Array) -> void:
	var back := VIEW_FROM.normalized()
	if WardrobeGear.PIECES.get(piece_name, {}).get("slot") in WardrobeGear.JEWELLERY:
		back = SalvageJewels.view_from(piece_name).normalized()
	elif piece_name == "rime_greaves":
		# The tall greave brings its partner into the edge of a frontal
		# picture. Show its profile and stop just behind the near boot.
		back = Vector3(1.0, 0.0, 0.4).normalized()
	var view := Basis.looking_at(-back, Vector3.UP)
	# The extent as this camera sees it.
	var seen := AABB(points[0] * view, Vector3.ZERO)
	for point in points:
		seen = seen.expand(point * view)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = maxf(seen.size.x, seen.size.y) * MARGIN
	var distance := seen.size.z + 1.0
	camera.transform = Transform3D(view, view * seen.get_center() + back * distance)
	if piece_name == "rime_greaves":
		camera.far = distance + seen.size.z * 0.5 + 0.002
	add_child(camera)
	camera.make_current()
