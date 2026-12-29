class_name ReadingStyle
extends Node
## Opt-in reading preferences for one scene. Preserve each control's own
## typography, including inherited values, so reset never freezes a theme.

var _percent := 100
var _contrast := false
var _previous := {}
var _waiting := {}


func _ready() -> void:
	get_tree().node_added.connect(_added)
	get_tree().node_removed.connect(_removed)
	apply(_percent, _contrast)


func apply(percent: int, contrast: bool) -> void:
	_percent = percent
	_contrast = contrast
	if not is_inside_tree() or (_previous.is_empty() and _percent == 100 and not _contrast):
		return
	_waiting.clear()
	for node: Node in _previous.keys():
		_restore(node)
	var scene := get_parent()
	for view: WardrobeView in scene.find_children("*", "WardrobeView", true, false):
		_wardrobe(view)
	if _percent == 100 and not _contrast:
		return
	for item: Control in scene.find_children("*", "Control", true, false):
		_control(item)
	for plate: Label3D in scene.find_children("*", "Label3D", true, false):
		_nameplate(plate)


func _is_text(node: Node) -> bool:
	return node is Label or node is Button or node is RichTextLabel or node is LineEdit


func _control(node: Control) -> void:
	if node is ArchetypePortrait and _percent != 100:
		# The finished portraits stop rendering. Stretching one while its
		# caption reflows would clear its texture, leaving an empty frame.
		_change(node, "size_flags_vertical", Control.SIZE_SHRINK_BEGIN)
	elif node is PanelContainer and node.get_parent() is CharacterCreator:
		# The outfit rows include a garment, a picture and two labels.
		# Leave room for all three and let the existing camera re-centre.
		if _percent != 100:
			_change(node, "offset_right", _pixels(node.custom_minimum_size.x))
	elif _is_text(node) and not node.find_parent("Wardrobe") is WardrobeView:
		_text(node)


func _added(node: Node) -> void:
	if _percent == 100 and not _contrast:
		return
	if not (_is_text(node) or node is Label3D or node is WardrobeView or node is PanelContainer or node is ArchetypePortrait):
		return
	if get_parent().is_ancestor_of(node):
		_queue(node)


func _removed(node: Node) -> void:
	_previous.erase(node)
	_waiting.erase(node)


func _queue(node: Node) -> void:
	# Creator and outfit cards set their type after adding children. Let
	# them finish laying out the whole row before reading the authored sizes.
	if _percent == 100 and not _contrast:
		return
	if _waiting.is_empty():
		_finish.call_deferred()
	_waiting[node] = true


func _finish() -> void:
	var pending := _waiting.keys()
	_waiting.clear()
	for node in pending:
		if not is_instance_valid(node) or not node.is_inside_tree():
			continue
		if node is WardrobeView:
			_wardrobe(node)
		elif node is Label3D:
			_nameplate(node)
		else:
			_control(node)


func _change(node: Node, property: String, value: Variant) -> void:
	if not _previous.has(node):
		_previous[node] = {}
	if not _previous[node].has(property):
		_previous[node][property] = node.get(property)
	node.set(property, value)


func _restore(node: Node) -> void:
	if not _previous.has(node):
		return
	for property: String in _previous[node]:
		# Null removes a theme override and restores inheritance.
		node.set(property, _previous[node][property])
	_previous.erase(node)


func _pixels(value: int) -> int:
	return roundi(value * _percent / 100.0)


func _nameplate(plate: Label3D) -> void:
	_change(plate, "font_size", _pixels(plate.font_size))
	if _contrast:
		_change(plate, "modulate", Color.WHITE)
		_change(plate, "outline_modulate", Color.BLACK)
		_change(plate, "outline_size", maxi(12, _pixels(plate.outline_size)))


func _text(node) -> void:
	if _percent != 100:
		var sizes := ["font_size"]
		if node is RichTextLabel:
			sizes = ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size", "mono_font_size"]
		for key: String in sizes:
			_change(node, "theme_override_font_sizes/" + key, _pixels(node.get_theme_font_size(key)))
		if node.get_parent() is LandTitle and node == node.get_parent()._name:
			# Keep the enlarged name above the stationary bronze divider.
			_change(node, "offset_top", -float(_pixels(UiTheme.FONT_LAND) - UiTheme.FONT_LAND))
	if _contrast:
		# Preserve the dark ink on the filled primary action and the amber
		# selection state. A keyline keeps text legible over bright scenery.
		var key := "default_color" if node is RichTextLabel else "font_color"
		var ink: Color = node.get_theme_color(key)
		var dark := ink.v < 0.3
		_change(node, "theme_override_colors/font_outline_color", Color.BLACK)
		_change(node, "theme_override_constants/outline_size", 1 if dark else 4)
		if node is Button:
			_change(node, "theme_override_colors/font_disabled_color", Color(UiTheme.BONE, 0.85))
		# Some controls re-colour their own labels as the selection moves.
		if ink.s < 0.32 and not (node is Button and node.has_theme_color_override(key) and not dark):
			_change(node, "theme_override_colors/" + key, Color.BLACK if dark else Color.WHITE)
	if node is OptionButton:
		_text(node.get_popup())


func _wardrobe(view: WardrobeView) -> void:
	var update := _queue.bind(view)
	if not view.resized.is_connected(update):
		view.resized.connect(update)
		view._cards.child_order_changed.connect(update)
	# The wardrobe changes fonts on resize and rebuilds cards when moving
	# between groups. Re-read its current layout, never a previously scaled one.
	var controls := view.find_children("*", "Control", true, false)
	for item: Control in controls:
		_restore(item)
	view._layout()
	if _percent == 100 and not _contrast:
		return
	for item: Control in controls:
		if _is_text(item):
			_text(item)
	if _percent == 100:
		return
	var title := view._title
	var hint := view._hint
	var top := maxf(hint.position.y, title.position.y + title.get_minimum_size().y)
	_change(hint, "position", Vector2(hint.position.x, top))
	_change(hint, "autowrap_mode", TextServer.AUTOWRAP_WORD_SMART)
	hint.update_minimum_size()
	_change(hint, "size", Vector2(view._actions.size.x, 0))
	var start := maxf(view._groups.position.y, top + hint.get_minimum_size().y + 3.0)
	for column: VBoxContainer in [view._groups, view._cards]:
		var bottom := column.position.y + column.size.y
		_change(column, "position", Vector2(column.position.x, start))
		_change(column, "size", Vector2(column.size.x, bottom - start))
