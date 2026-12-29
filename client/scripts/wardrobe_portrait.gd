class_name WardrobePortrait
extends SubViewportContainer
## In the wardrobe the character stands in the same light as the garments.
## A separate world keeps cave walls out of the way, even as the view turns.

const WHOLE := 2.22
const CENTRE := Vector3(0, 0.94, 0)

var _studio := SubViewport.new()
var _camera := Camera3D.new()
var _body: Node3D
var _angle := 0.0
var _piece := ""
var _detail := false


func setup() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_studio.transparent_bg = true
	_studio.own_world_3d = true
	_studio.msaa_3d = Viewport.MSAA_4X
	add_child(_studio)
	ArchetypePortrait.light_studio(_studio)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-30.0, -138.0, 0.0)
	rim.light_color = Color(0.7, 0.88, 1.0)
	rim.light_energy = 2.4
	_studio.add_child(rim)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_studio.add_child(_camera)
	_camera.make_current()


func dress(recipe: Dictionary, session: Dictionary) -> void:
	if _body != null:
		_body.free()
	_body = CharacterFactory.build(recipe, session)
	_studio.add_child(_body)


func turn(direction: int) -> void:
	_angle += direction * PI / 4.0
	_frame()


func inspect(piece: String, detail: bool) -> void:
	_piece = piece
	_detail = detail and piece != ""
	_frame()


func _frame() -> void:
	var target := CENTRE
	_camera.size = WHOLE
	if _detail:
		# A ring must follow its finger as the player turns. Use the actual
		# posed mesh rather than the kit's outstretched hand in the bind pose.
		var skeleton := CharacterFactory.find_skeleton(_body)
		var worn := skeleton.get_node_or_null(CharacterFactory.EQUIP_PREFIX + _piece) as MeshInstance3D
		if worn != null:
			var points := CharacterFactory.cpu_skin(skeleton, worn)
			if not points.is_empty():
				var bounds := AABB(points[0], Vector3.ZERO)
				for point in points:
					bounds = bounds.expand(point)
				target = skeleton.global_transform * bounds.get_center()
				_camera.size = clampf(bounds.size.length() * 1.35, 0.22, WHOLE)
	_camera.position = target + Vector3(0, 0.22, 3.0).rotated(Vector3.UP, _angle)
	_camera.look_at(target, Vector3.UP)
