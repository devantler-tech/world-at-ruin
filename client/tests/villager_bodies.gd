class_name VillagerBodies
extends RefCounted
## The kit's two body names are the wrong way round (#2027), so generated women
## have men's bodies and men have women's. The recorded people were made that
## way. Until the generator is corrected, tests accept the records with both
## names as they are, or with both exchanged. Nothing else may differ, and the
## whole population must use the same way.

const EXCHANGED := {"body_female": "body_male", "body_male": "body_female"}


## True once the generator gives a known man the body that really is a man's.
static func corrected() -> bool:
	return (NpcGen.recipe_for("Marin", NpcGen.ARCHETYPE_VILLAGER)["shapes"] as Dictionary).has("body_female")


## A recorded recipe as the generator should make it today.
static func recipe(recorded: String) -> Dictionary:
	var out: Dictionary = JSON.parse_string(recorded)
	# Godot parses every JSON number as float; generation uses an integer version.
	out["version"] = int(out["version"])
	if corrected():
		var shapes := {}
		for shape: String in out.get("shapes", {}):
			shapes[EXCHANGED.get(shape, shape)] = out["shapes"][shape]
		out["shapes"] = shapes
	return out


## The same as text, which is what the records are compared by.
static func text(recorded: String) -> String:
	return JSON.stringify(recipe(recorded))
