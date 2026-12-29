class_name GameBindings
extends RefCounted
## Edits are sparse overrides of the playable controls. Keep the first map
## for the life of this process so a second page or scene can still reset it.

const ACTIONS := {
	"move_forward": "Move forward", "move_back": "Move back",
	"move_left": "Move left", "move_right": "Move right",
	"jump": "Jump", "sprint": "Sprint", "interact": "Interact",
	"character_editor": "Reshape character", "toggle_hints": "Show controls",
	"toggle_devlog": "Development log",
}
const DIRECTIONS := {
	JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down",
	JOY_BUTTON_DPAD_LEFT: "D-pad left", JOY_BUTTON_DPAD_RIGHT: "D-pad right",
}

static var _original := {}
var _slots := {}


func _init() -> void:
	Player.ensure_input_actions()
	for action: String in ACTIONS:
		if not _original.has(action):
			_original[action] = InputMap.action_get_events(action)
		var key := 0
		for i in _original[action].size():
			var event: InputEvent = _original[action][i]
			var pad := event is InputEventJoypadButton
			if not pad and event is not InputEventKey:
				continue
			var id := action + (":pad" if pad else ":%d" % key)
			var title: String = ACTIONS[action]
			if not pad:
				key += 1
				if key > 1:
					title += " %d" % key
			_slots[id] = {"id": id, "action": action, "label": title, "pad": pad,
				"index": i, "code": event.button_index if pad else event.physical_keycode}


static func key_choices() -> Array:
	var keys := range(KEY_A, KEY_Z + 1) + range(KEY_0, KEY_9 + 1)
	keys.append_array([KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_SPACE, KEY_SHIFT,
		KEY_CTRL, KEY_ALT, KEY_ENTER, KEY_BACKSPACE, KEY_DELETE, KEY_INSERT,
		KEY_HOME, KEY_END, KEY_PAGEUP, KEY_PAGEDOWN, KEY_COMMA, KEY_PERIOD,
		KEY_MINUS, KEY_EQUAL, KEY_SLASH, KEY_SEMICOLON, KEY_APOSTROPHE,
		KEY_BRACKETLEFT, KEY_BRACKETRIGHT, KEY_BACKSLASH, KEY_QUOTELEFT])
	keys.append_array(range(KEY_F1, KEY_F10))
	keys.append_array([KEY_F11, KEY_F12])
	keys.append_array(range(KEY_KP_0, KEY_KP_9 + 1))
	return keys


static func pad_choices() -> Array:
	var buttons := InputDevice.PAD_BUTTON_NAMES.keys()
	buttons.erase(JOY_BUTTON_START)
	buttons.erase(JOY_BUTTON_B)
	return buttons + DIRECTIONS.keys()


static func pad_name(code: int) -> String:
	return DIRECTIONS.get(code, InputDevice.PAD_BUTTON_NAMES.get(code, ""))


func slots() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	rows.assign(_slots.values())
	return rows


func label(id: String, edits: Dictionary) -> String:
	var slot: Dictionary = _slots[id]
	var code := int(edits.get(id, slot.code))
	return pad_name(code) if slot.pad else OS.get_keycode_string(code)


## Returns an explanation without changing anything on rejection. Picking
## a standard key again removes the override, including secondary keys.
func assign(id: String, event: InputEvent, edits: Dictionary) -> String:
	if not _slots.has(id):
		return "Choose a control first."
	var code: int
	if _slots[id].pad:
		if event is not InputEventJoypadButton:
			return "Choose a controller button."
		code = event.button_index
	else:
		if event is not InputEventKey:
			return "Choose a keyboard key."
		code = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	var proposed := edits.duplicate()
	proposed[id] = code
	var problem := validate(proposed)
	if not problem.is_empty():
		return problem
	if code == _slots[id].code:
		edits.erase(id)
	else:
		edits[id] = code
	return ""


## Check all slots together, including the ones left at their defaults.
## This accepts a valid swap on disk regardless of dictionary order.
func validate(edits: Dictionary) -> String:
	if not _slots.has_all(edits.keys()):
		return "An unknown control was selected."
	var used := {true: {}, false: {}}
	var allowed := {true: pad_choices(), false: key_choices()}
	for id: String in _slots:
		var slot: Dictionary = _slots[id]
		var code: Variant = edits.get(id, slot.code)
		# JSON decodes whole numbers as floats. Array membership is type-sensitive.
		if (typeof(code) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(code) or code != int(code)
				or int(code) not in allowed[slot.pad]):
			if slot.pad:
				return "Choose another button. B and Start are for menus."
			return "Choose another key. Escape, F10 and Tab are for menus."
		var assigned: Dictionary = used[slot.pad]
		if assigned.has(int(code)):
			return "%s and %s both use %s." % [assigned[int(code)], slot.label, label(id, edits)]
		assigned[int(code)] = slot.label
	return ""


## Rebuild only gameplay actions, preserving order, deadzones and stick
## events. Leave Godot's UI actions available even after a complete remap.
func apply(edits: Dictionary) -> bool:
	if not validate(edits).is_empty():
		return false
	var next := _original.duplicate(true)
	for id: String in edits:
		var slot: Dictionary = _slots[id]
		var event: InputEvent = next[slot.action][slot.index].duplicate()
		if slot.pad:
			event.button_index = int(edits[id])
		else:
			event.physical_keycode = int(edits[id])
		next[slot.action][slot.index] = event
	for action: String in next:
		if InputMap.action_get_events(action) == next[action]:
			continue
		Input.action_release(action)
		InputMap.action_erase_events(action)
		for event: InputEvent in next[action]:
			InputMap.action_add_event(action, event)
	return true
