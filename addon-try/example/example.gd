extends Node3D
## One person and a few sliders. Everything the add-on needs is in _rebuild().

const SLIDERS := {
	"body_female": 0.0, "body_aged": 0.0, "body_heavy": 0.0, "body_slim": 0.0,
	"torso_muscle": 0.4, "shoulders_broad": 0.3, "jaw_wide": 0.2, "nose_strong": 0.0,
}

var _shapes := SLIDERS.duplicate()
var _skin := "skin_male_light"
var _person: Node3D


func _ready() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.fov = 36.0
	camera.position = Vector3(-0.35, 1.1, 3.2)
	camera.look_at(Vector3(-0.35, 0.9, 0))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 30, 0)
	add_child(sun)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.16, 0.18, 0.22)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.5, 0.55, 0.65)
	add_child(world)
	_add_controls()
	_rebuild()


func _rebuild() -> void:
	if _person:
		_person.queue_free()
	_person = CharacterFactory.build({
		"version": 3,
		"skin": _skin,
		"shapes": _shapes,
		"equipment": {"torso": "shirt_ragged", "legs": "pants_wool", "feet": "boots_worn"},
	})
	add_child(_person)


func _add_controls() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var box := VBoxContainer.new()
	box.position = Vector2(16, 16)
	box.custom_minimum_size.x = 240
	layer.add_child(box)
	var skins := OptionButton.new()
	for skin: String in CharacterFactory.skins_registry()["skins"]:
		skins.add_item(skin)
		if skin == _skin:
			skins.select(skins.item_count - 1)
	skins.item_selected.connect(func(index: int) -> void:
		_skin = skins.get_item_text(index)
		_rebuild())
	box.add_child(skins)
	for shape: String in SLIDERS:
		var label := Label.new()
		label.text = shape
		box.add_child(label)
		var slider := HSlider.new()
		slider.max_value = 1.0
		slider.step = 0.01
		slider.value = SLIDERS[shape]
		# A slider needs no new person: this changes the one on screen.
		slider.value_changed.connect(func(value: float) -> void:
			_shapes[shape] = value
			CharacterFactory.set_shape_weight(_person, shape, value))
		box.add_child(slider)
