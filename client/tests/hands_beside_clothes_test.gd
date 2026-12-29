extends Node
## The hands of a person hang and swing beside the clothes, never inside them.
## A bone check misses this: the shoulder joints stay where they are while broad
## hips and thick hands move the skin. So measure the drawn hand against the drawn
## shirt and trousers, from the outside in, for the presets and for extreme builds.

const DRESS := {"torso": "shirt_ragged", "legs": "pants_wool", "feet": "boots_worn"}
const BUILDS := {
	"plain": {},
	"heavy": {"body_heavy": 1.0, "belly": 1.0, "hips_wide": 1.0},
	"old man": {"body_aged": 1.0, "body_male": 1.0},
}
## Skin may rest on cloth. More than this and the fingers disappear.
const MOST_INSIDE_MM := 9.0
const MOST_OUTSIDE_MM := 45.0
const STANDING := [1.0, 8.0, 18.0, 28.0]

var _oracle: Node


func _ready() -> void:
	_oracle = load("res://tests/equipment_visibility_test.gd").new() as Node
	var problem := ""
	for preset: String in ["wanderer", "villager", "elder", "brute"]:
		if problem.is_empty():
			problem = _check(preset, CharacterFactory.load_recipe("res://recipes/%s.json" % preset))
	for build: String in BUILDS:
		if problem.is_empty():
			problem = _check(build, {"version": 3, "equipment": DRESS, "shapes": BUILDS[build]})
	_oracle.free()
	if problem.is_empty():
		print("TEST PASS — every hand hangs and swings beside the clothes")
	else:
		print("TEST FAIL — ", problem)
	get_tree().quit(0 if problem.is_empty() else 1)


func _check(label: String, recipe: Dictionary) -> String:
	var person := CharacterFactory.build(recipe)
	add_child(person)
	var driver := WalkLocomotion.new()
	add_child(driver)
	driver.bind(person)
	var skeleton := CharacterFactory.find_skeleton(person)
	var idle := person.get_node("BreathingIdle") as BreathingIdle
	var standing := INF
	for time: float in STANDING:
		idle.synchronize_to(time)
		standing = minf(standing, _gap(skeleton))
	var walking := INF
	for tick in 60:
		driver.advance_motion(1.6, true, false, 1.0 / 60.0)
		if tick % 6 == 0:
			walking = minf(walking, _gap(skeleton))
	driver.free()
	person.free()
	print("%s: hand to clothes %.0f mm standing, %.0f mm walking" % [label, standing, walking])
	if minf(standing, walking) < -MOST_INSIDE_MM:
		return "%s: a hand is %.0f mm inside the clothes" % [label, -minf(standing, walking)]
	if standing > MOST_OUTSIDE_MM:
		return "%s: the arms stand %.0f mm away from the body" % [label, standing]
	return ""


## The smallest distance in millimetres from a hand in to the clothes beside it,
## negative inside. Points that pass in front of or behind the clothes don't count.
func _gap(skeleton: Skeleton3D) -> float:
	skeleton.force_update_all_bone_transforms()
	var body := CharacterFactory.find_skinned_mesh(skeleton)
	var built: PackedVector3Array = body.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var skin: PackedVector3Array = _oracle.call("drawn", skeleton, body)[0]
	var least := INF
	for piece: String in ["shirt_ragged", "pants_wool"]:
		var garment := skeleton.get_node_or_null(CharacterFactory.EQUIP_PREFIX + piece) as MeshInstance3D
		if garment == null:
			continue
		var cloth: PackedVector3Array = _oracle.call("drawn", skeleton, garment)[0]
		var faces := PackedVector3Array()
		for corner: int in garment.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]:
			faces.append(cloth[corner] * 1000.0)
		var surface := TriangleMesh.new()
		surface.create_from_faces(faces)
		for i in range(0, built.size(), 2):
			# The hands reach out to the side and forward in the kit's own pose.
			if absf(built[i].x) < 0.38 or built[i].z < 0.17:
				continue
			var at := skin[i] * 1000.0
			var side := signf(at.x)
			var hit := surface.intersect_segment(at + Vector3(side * 400.0, 0, 0), at - Vector3(side * 150.0, 0, 0))
			if not hit.is_empty():
				least = minf(least, side * (at.x - (hit.position as Vector3).x))
	return least
