class_name BreathingIdle
extends Node
## A body's own clock. A controller samples it before solving the stance
## against the floor. A portrait draws it directly. Never overwrite the
## player's planted legs with an idle pose between physics ticks.

const BREATH_PERIOD := 4.3
const SHIFT_PERIOD := 43.0
const BREATH_CAPTURE_TIME := 1.0

@export var phase_offset := 0.0
var controlled := false
var pose: HumanPose
var _t := 0.0


static func apply_at(skeleton: Skeleton3D, t: float) -> void:
	var sample := HumanPose.new(skeleton)
	sample.stand(t)
	sample.draw()


func _ready() -> void:
	var skeleton := CharacterFactory.find_skeleton(get_parent())
	if skeleton == null:
		push_error("BreathingIdle needs a skeleton")
		set_process(false)
		return
	pose = HumanPose.new(skeleton)
	synchronize_to(phase_offset)


func _process(delta: float) -> void:
	if not controlled:
		synchronize_to(_t + delta)


func step_clock(dt: float) -> void:
	if is_processing():
		_t += dt


func current_time() -> float:
	return _t


func synchronize_to(time: float) -> bool:
	_t = time
	if pose == null:
		return false
	pose.stand(_t)
	pose.draw()
	return true


func freeze_at(elapsed: float = BREATH_CAPTURE_TIME) -> bool:
	set_process(false)
	return synchronize_to(phase_offset + elapsed)
