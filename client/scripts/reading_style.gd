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
	for creator: CharacterCreator in scene.find_children("*", "CharacterCreator", true, false):
		_portraits(creator)
	if _percent == 100 and not _contrast:
		return
	for item: Control in scene.find_children("*", "Control", true, false):
		_control(item)
	for plate: Label3D in scene.find_children("*", "Label3D", true, false):
		_nameplate(plate)


func _is_text(node: Node) -> bool:
	return node is Label or node is Button or node is RichTextLabel or node is LineEdit


func _control(node: Control) -> void:
	if _portrait_screen(node) != null:
		return
	if node is PanelContainer and node.get_parent() is CharacterCreator:
		# The outfit rows include a garment, a picture and two labels.
		# Leave room for all three and let the existing camera re-centre.
		if _percent != 100:
			_change(node, "offset_right", _pixels(node.custom_minimum_size.x))
	elif _is_text(node) and not node.find_parent("Wardrobe") is WardrobeView:
		_text(node)


func _added(node: Node) -> void:
	if _percent == 100 and not _contrast:
		return
	if not (_is_text(node) or node is Label3D or node is WardrobeView or node is PanelContainer):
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
	var screens := {}
	for node in pending:
		if not is_instance_valid(node) or not node.is_inside_tree():
			continue
		var creator := _portrait_screen(node)
		if node is WardrobeView:
			_wardrobe(node)
		elif creator != null:
			screens[creator] = true
		elif node is Label3D:
			_nameplate(node)
		else:
			_control(node)
	# Its controls read their new theme sizes only after this pass.
	for creator: CharacterCreator in screens:
		_portraits.call_deferred(creator)


func _change(node: Node, property: String, value: Variant) -> void:
	if not _previous.has(node):
		_previous[node] = {}
	if not _previous[node].has(property):
		_previous[node][property] = node.get(property)
	node.set(property, value)


func _restore(node: Node) -> void:
	if node is OptionButton:
		_restore(node.get_popup())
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
	_restore(view)
	view._layout()
	if _percent == 100 and not _contrast:
		return
	for item: Control in controls:
		if _is_text(item):
			_text(item)
	if _percent == 100:
		return
	_change(view._hint, "autowrap_mode", TextServer.AUTOWRAP_WORD_SMART)
	_change(view, "enlarged", true)
	# Every region has to stay on screen. The heading is large already, so
	# it keeps its size and the rows close up to make room for the words.
	var heading := roundi(24 * CreatorStage.units(view.size))
	view._title.add_theme_font_size_override("font_size", heading)
	view._groups.add_theme_constant_override("separation", 0)
	for card: Button in view._cards.get_children():
		card.get_node("Row/Words").add_theme_constant_override("separation", 0)
	view._fit_sections()


## The trial creator with the row of portraits, if [param node] belongs to it.
## It sizes its own lettering, so the whole screen is enlarged at once.
func _portrait_screen(node: Node) -> CharacterCreator:
	while node != null and not node is CharacterCreator and not node is WardrobeView:
		node = node.get_parent()
	var creator := node as CharacterCreator
	return creator if creator != null and creator._leaf != null else null


func _portraits(creator: CharacterCreator) -> void:
	if creator._leaf == null:
		return
	var update := _queue.bind(creator)
	if not creator._stage.resized.is_connected(update):
		creator._stage.resized.connect(update)
	var controls: Array[Node] = creator._leaf._panel.find_children("*", "Control", true, false)
	controls.append_array(creator._stage.turns.get_children())
	for item: Control in controls:
		_restore(item)
	creator._leaf._layout()
	if _percent == 100 and not _contrast:
		return
	for item: Control in controls:
		if _is_text(item):
			_text(item)
	if _percent == 100:
		return
	# A larger name needs a taller strip below its portrait.
	for seal: Control in creator._leaf._roster.get_children():
		_change(seal.get_node("Name"), "offset_top", _pixels(seal.get_node("Name").offset_top))
		for plate: Control in [seal.get_node("Bust"), seal.get_node("Ground")]:
			_change(plate, "offset_bottom", _pixels(plate.offset_bottom))
