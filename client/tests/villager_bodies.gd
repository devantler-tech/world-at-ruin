class_name VillagerBodies
extends RefCounted
## The kit's two body names are the wrong way round (#2027), so generated women
## have men's bodies and men have women's. The recorded people were made that
## way. The generator now gives everyone the right body, so both names are
## exchanged when a record is read. Nothing else may differ.

const EXCHANGED := {"body_female": "body_male", "body_male": "body_female"}


## A recorded recipe as the generator should make it today.
static func recipe(recorded: String) -> Dictionary:
	var out: Dictionary = JSON.parse_string(recorded)
	# Godot parses every JSON number as float; generation uses an integer version.
	out["version"] = int(out["version"])
	var shapes := {}
	for shape: String in out.get("shapes", {}):
		shapes[EXCHANGED.get(shape, shape)] = out["shapes"][shape]
	out["shapes"] = shapes
	return out


## The same as text, which is what the records are compared by.
static func text(recorded: String) -> String:
	return JSON.stringify(recipe(recorded))
