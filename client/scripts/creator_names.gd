class_name CreatorNames
extends RefCounted
## What the character creator calls each choice on screen.
##
## Saved characters hold the kit's own names ("shirt_ragged"), and those can
## never change. The words a player reads are kept here instead, so they can be
## improved without touching a save. A menu item carries the saved name as its
## metadata: never read a choice back from its visible text.

const NAMES := {
	# Outfit
	"cinder_jack": "Cinder jack",
	"kiln_mantle": "Kiln mantle",
	"fen_breeches": "Fen breeches",
	"shard_chausses": "Shard chausses",
	"rime_greaves": "Rime greaves",
	"reed_hat": "Reed hat",
	"bell_bracers": "Bell bracers",
	"thorn_guards": "Thorn guards",
	"knot_sash": "Knot sash",
	"toll_belt": "Toll belt",
	"plate_girdle": "Plate girdle",
	"ferry_apron": "Ferry apron",
	"split_kilt": "Split kilt",
	"brass_tassets": "Brass tassets",
	"kiln_torc": "Kiln torc",
	"shard_collar": "Shard collar",
	"tide_chain": "Tide chain",
	"slag_signet_l": "Slag signet",
	"slag_signet_r": "Slag signet",
	"moon_loop_l": "Moon loop",
	"moon_loop_r": "Moon loop",
	"thorn_band_l": "Thorn band",
	"thorn_band_r": "Thorn band",
	"sun_dial_1": "Sun dial",
	"sun_dial_2": "Sun dial",
	"rift_bell_1": "Rift bell",
	"rift_bell_2": "Rift bell",
	"fang_fan_1": "Fang fan",
	"fang_fan_2": "Fang fan",
	"ashen_bindings": "Ashen bindings",
	"boots_worn": "Worn boots",
	"pants_wool": "Wool trousers",
	"relic_goggles": "Relic goggles",
	"ruin_drake_helm": "Ruin drake helm",
	"shirt_ragged": "Ragged shirt",
	"shoes_cloth": "Cloth shoes",
	# Skin
	"skin_female_aged": "Weathered, female",
	"skin_female_light": "Light, female",
	"skin_female_mid": "Medium, female",
	"skin_male_aged": "Weathered, male",
	"skin_male_deep": "Deep, male",
	"skin_male_light": "Light, male",
	"skin": "Tone",
	# Shaping. The section heading already says which part of the body it is.
	"arms_heavy": "Arm weight",
	"arms_muscle": "Arm muscle",
	"belly": "Belly",
	"body_aged": "Age",
	# The kit was made with these two the wrong way round (#2027). The saved names
	# stay, so existing characters keep their bodies; players read the right words.
	"body_female": "Male",
	"body_heavy": "Heavy",
	"body_male": "Female",
	"body_slim": "Slim",
	"buttocks_full": "Seat",
	"chin_prominent": "Chin",
	"head_aged": "Aged face",
	"head_heavy": "Full face",
	"head_round": "Round face",
	"head_square": "Square face",
	"hips_wide": "Hips",
	"jaw_wide": "Jaw",
	"legs_heavy": "Leg weight",
	"legs_muscle": "Leg muscle",
	"neck_thick": "Neck",
	"nose_hump": "Nose bridge",
	"nose_strong": "Nose size",
	"phenotype_african": "African",
	"phenotype_asian": "Asian",
	"phenotype_caucasian": "European",
	"shoulders_broad": "Shoulders",
	"torso_broad": "Chest width",
	"torso_muscle": "Chest muscle",
	"torso_vshape": "Taper",
	"waist_slim": "Narrow waist",
}


## The words shown for a saved name. A name nobody has written words for yet is
## still shown readably, so a new piece can never vanish from the screen.
static func label(saved_name: String) -> String:
	return String(NAMES.get(saved_name, saved_name.replace("_", " ").capitalize()))


## Adds a choice whose text is for the player and whose metadata is for the save.
static func add_choice(picker: OptionButton, saved_name: String, text := "") -> void:
	picker.add_item(text if text != "" else label(saved_name))
	picker.set_item_metadata(picker.item_count - 1, saved_name)


## The saved name behind a choice; "" is the choice that wears nothing.
static func saved_name_at(picker: OptionButton, index: int) -> String:
	return String(picker.get_item_metadata(index))


## Selects the choice holding this saved name, or the first one when the menu
## does not offer it.
static func select_saved_name(picker: OptionButton, saved_name: String) -> void:
	picker.select(0)
	for index in picker.item_count:
		if saved_name_at(picker, index) == saved_name:
			picker.select(index)
