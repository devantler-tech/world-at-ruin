class_name GentleStart
extends Node
## Shows the finished world bit by bit, then switches the expensive effects on
## one after the other.
##
## Drawing everything for the first time in ONE picture took five to nine seconds on
## slow graphics cards. macOS stops graphics work after about six, and the game
## crashed (#2015). Spread out, no picture took longer than about two.
##
## Nothing is different afterwards: every node and every effect gets back exactly
## the state it had. A plain dark cover hides the half-built world meanwhile.

signal finished

## Pictures to draw before the world starts to appear, and between two effects.
const PAUSE := 3
## Pictures over which the world appears.
const WORLD_PICTURES := 20

var _hidden: Array[Node3D] = []
var _per_picture := 1
var _effects: Array[Array] = []
var _wait := PAUSE
var _seen := -1
## How many pictures have been drawn. A covered window draws none, so the world must
## wait: otherwise all of it lands in the first picture after the player comes back.
## Headless runs never draw and count their steps instead.
var pictures_drawn: Callable = (Engine.get_process_frames
	if DisplayServer.get_name() == "headless" else Engine.get_frames_drawn)
var _cover: CanvasLayer


## Hides [param parts] and switches the effects off. Call it once everything is
## built and before the first picture.
func begin(parts: Array[Node3D], environment: Environment, sun: DirectionalLight3D) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for part in parts:
		if part.visible:
			part.visible = false
			_hidden.append(part)
	_per_picture = maxi(1, ceili(_hidden.size() / float(WORLD_PICTURES)))
	for effect: Array in [
			[sun, "shadow_enabled"],
			[environment, "ssao_enabled"],
			[environment, "volumetric_fog_enabled"],
			[environment, "sdfgi_enabled"]]:
		if effect[0].get(effect[1]):
			effect[0].set(effect[1], false)
			_effects.append(effect)
	_cover = CanvasLayer.new()
	_cover.layer = -1
	var dark := ColorRect.new()
	dark.color = Color.BLACK
	dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cover.add_child(dark)
	add_child(_cover)


func _process(_delta: float) -> void:
	var drawn: int = pictures_drawn.call()
	if drawn == _seen:
		return
	_seen = drawn
	if _wait > 0:
		_wait -= 1
		return
	if not _hidden.is_empty():
		for i in mini(_per_picture, _hidden.size()):
			var part: Variant = _hidden.pop_front()
			if is_instance_valid(part):
				part.visible = true
		return
	_wait = PAUSE
	if not _effects.is_empty():
		var effect: Array = _effects.pop_front()
		effect[0].set(effect[1], true)
		return
	print("WORLD_SHOWN")
	finished.emit()
	queue_free()
