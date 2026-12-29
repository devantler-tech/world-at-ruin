extends Node
## Measure the load at the belt and the swing from the actual kit.
## Use local displacements from each body's own resting height.

func _ready() -> void:
	for speed: float in [6.0, 10.5]:
		var ordinary := _measure("wanderer", speed)
		var heavy := _measure("brute", speed)
		if heavy.x - ordinary.x < 0.017 or heavy.y - ordinary.y < 0.018:
			print("TEST FAIL — the Brute needs a lower centre and steadier forward drive")
			get_tree().quit(1)
			return
	print("TEST PASS — a broad build carries weight lower on both running gaits")
	get_tree().quit(0)


func _measure(key: String, speed: float) -> Vector3:
	var body := CharacterFactory.build(CharacterFactory.load_recipe("res://recipes/%s.json" % key))
	add_child(body)
	var driver := WalkLocomotion.new()
	add_child(driver)
	driver.bind(body)
	var rig := CharacterFactory.find_skeleton(body)
	var pelvis := rig.find_bone("pelvis")
	var neck := rig.find_bone("neck_01")
	var rest := rig.get_bone_global_rest(pelvis).origin.y
	var values := Vector3.ZERO
	for tick in 960:
		driver.advance_motion(speed, true, speed > 6.0, 1.0 / 240.0)
		var belt := rig.get_bone_global_pose(pelvis).origin
		values.x += rest - belt.y
		values.y += rig.get_bone_global_pose(neck).origin.z - belt.z
	values /= 960.0
	print("%s %.1f m/s mean belt drop %.1f mm, forward neck offset %.1f mm" % [
		key, speed, 1000.0 * values.x, 1000.0 * values.y])
	driver.free()
	body.free()
	return values
