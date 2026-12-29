extends Node
## Regression test for the wanderer's breathing idle (#243, second slice of
## #224, part of #123).
##
## Observe the composed pose for more than half a minute at 60 Hz. A
## transfer can pass through level hips and migrate to either leg. It must
## still look like contrapposto when loaded. No fixed sine, pose axis, or
## short period is assumed. The fingerprint, distinct recipe clocks and
## reproducible capture remain independent checks.
##
## Run: godot --headless --path client res://tests/breathing_idle_test.tscn

const GOLDEN := "res://tests/data/golden_recipe_v1.json"

const HZ := 60
const PHASE_SAMPLES := 36 * HZ
const BONES := ["spine_02", "spine_03", "clavicle_l", "clavicle_r", "pelvis"]
const MIN_CHANNEL_TRAVEL := 0.2

## How far a frozen bone may sit from its expected pose, as `1 - |dot|` between
## the two rotations, before law 8 calls it a different phase.
##
## MEASURED, not chosen (godot 4.7.1, golden_recipe_v1), worst driven bone:
##
##   correct freeze                      0.00000018   <- float32 pose storage
##   stopped but never posed             0.00009876
##   posed ignoring phase_offset         0.00006592
##
## 1e-5 sits ~56x above the noise and ~7x under the nearer of the two defects.
##
## ⚠️ `Quaternion.angle_to` is deliberately NOT used here. It computes
## `acos(2*dot^2 - 1)`, and `acos` has an infinite derivative at 1 — so the
## float32 rounding in a correctly-stored pose comes back as ~0.0012 rad and a
## PERFECT freeze fails. That is not hypothetical: the first draft of this law
## used `angle_to` with a 1e-4 rad tolerance and reported spine_02 at 0.001196
## rad while `want` and `got` printed identical to six decimals. `1 - |dot|` is
## well-conditioned in exactly the region this law lives in.
const FREEZE_POSE_EPSILON := 1e-5

## The stance thresholds, matching rest_stance_test — these are the same laws,
## re-asserted under motion rather than new ones.
const MIN_HIP_TILT := 0.004
const MIN_SHOULDER_TILT := 0.004

## Minimum shoulder lift across one breath, in metres. Set from a measurement
## of the rig rather than by feel — a clavicle moves its shoulder joint about
## 7.8 mm per 3 degrees, and this floor is what stops the amplitude being
## quietly tuned down to something a test can prove and an eye cannot see.
const MIN_SHOULDER_RISE := 0.003

## Minimum front-to-back travel of the head across one breath, in metres.
const MIN_CHEST_TRAVEL := 0.003

var _failed := false


func _ready() -> void:
	var recipe = CharacterFactory.load_recipe(GOLDEN)
	if not (recipe is Dictionary):
		_fail("could not load %s" % GOLDEN)
		return
	var instance := CharacterFactory.build(recipe)
	if instance == null:
		_fail("CharacterFactory.build returned null for the golden recipe")
		return
	add_child(instance)
	var skeleton := CharacterFactory.find_skeleton(instance)
	if skeleton == null:
		_fail("built character has no skeleton")
		return

	if not _check_idle_track(skeleton):
		return
	if not _check_inhale_opens_the_chest(skeleton):
		return
	if not _check_idle_cannot_move_a_fingerprint(instance, skeleton):
		return
	if not _check_phase_is_deterministic_per_recipe(recipe):
		return
	if not _check_freeze_pins_a_real_pose(recipe):
		return

	print("TEST PASS — idle is bounded and continuous at %d samples, opens the chest and preserves identity and capture phase" % PHASE_SAMPLES)
	get_tree().quit(0)


## Check the skeleton, including interpolation and wrap boundaries, rather
## than imposing the periods or waveform of the original implementation.
func _check_idle_track(skeleton: Skeleton3D) -> bool:
	var indices: Array[int] = []
	for bone_name: String in BONES:
		var bone := skeleton.find_bone(bone_name)
		if bone < 0:
			_fail("missing idle bone " + bone_name)
			return false
		indices.append(bone)
	var initial: Array[Quaternion] = []
	var previous: Array[Quaternion] = []
	var largest: Array[float] = []
	var loaded := 0
	for i in PHASE_SAMPLES:
		var t := float(i) / HZ
		BreathingIdle.apply_at(skeleton, t)
		for j in indices.size():
			var q := skeleton.get_bone_pose_rotation(indices[j])
			if i == 0:
				initial.append(q)
				previous.append(q)
				largest.append(0.0)
			var step := rad_to_deg(LocomotionTestSupport.rotation_distance(previous[j], q))
			var amplitude := rad_to_deg(LocomotionTestSupport.rotation_distance(initial[j], q))
			if not q.is_finite() or step > 1.0 or amplitude > 20.0:
				_fail("idle %s moved %.3f° in one tick, %.3f° since the start at %.3f s" %
					[BONES[j], step, amplitude, t])
				return false
			previous[j] = q
			largest[j] = maxf(largest[j], amplitude)
		var left := _posed(skeleton, "foot_l")
		var right := _posed(skeleton, "foot_r")
		var centre := _posed(skeleton, "pelvis").x
		if left.x <= centre or right.x >= centre:
			_fail("feet crossed the pelvis at %.3f s" % t)
			return false
		var hips := _posed(skeleton, "thigh_l").y - _posed(skeleton, "thigh_r").y
		var shoulders := _posed(skeleton, "clavicle_l").y - _posed(skeleton, "clavicle_r").y
		if absf(hips) >= MIN_HIP_TILT:
			if shoulders * hips > 0.0 and absf(shoulders) >= MIN_SHOULDER_TILT:
				_fail("shoulders and hips tilt together at %.3f s" % t)
				return false
			if absf(shoulders) >= MIN_SHOULDER_TILT:
				loaded += 1
	for j in indices.size():
		if largest[j] < MIN_CHANNEL_TRAVEL:
			_fail("%s moves only %.3f° over the full track" % [BONES[j], largest[j]])
			return false
	if loaded < PHASE_SAMPLES / 2:
		_fail("hips and shoulders show opposed load in only %d/%d samples" % [loaded, PHASE_SAMPLES])
		return false
	return true


## The chest opens on an inhale. Measure sustained breaths across motion,
## not one fixed peak which may coincide with a larger transfer or glance.
## Track each shoulder relative to its clavicle, and the head relative to
## the spine, to exclude the common translation of the body.
func _chest(skeleton: Skeleton3D, t: float) -> Vector3:
	BreathingIdle.apply_at(skeleton, t)
	return Vector3(
		_posed(skeleton, "upperarm_l").y - _posed(skeleton, "clavicle_l").y,
		_posed(skeleton, "upperarm_r").y - _posed(skeleton, "clavicle_r").y,
		_posed(skeleton, "spine_02").z - _posed(skeleton, "head").z)


func _check_inhale_opens_the_chest(skeleton: Skeleton3D) -> bool:
	var cycles := 0
	var last := -INF
	for i in 320:
		var t := 0.1 * i
		if t - last < 3.0:
			continue
		var rise := _chest(skeleton, t + 2.0) - _chest(skeleton, t)
		if minf(rise.x, rise.y) >= MIN_SHOULDER_RISE and rise.z >= MIN_CHEST_TRAVEL:
			cycles += 1
			last = t
	if cycles < 3:
		_fail("only %d breaths lifted both shoulders and opened the chest" % cycles)
		return false
	return true


## 6. The idle writes poses, so it cannot move a character's identity.
##
## Without this, attaching the idle to every character would make each one's
## fingerprint a function of when it was sampled — and the fingerprint is what
## several suites use as a character's identity.
func _check_idle_cannot_move_a_fingerprint(instance: Node3D, skeleton: Skeleton3D) -> bool:
	skeleton.reset_bone_poses()
	skeleton.force_update_all_bone_transforms()
	var before := CharacterFactory.fingerprint(instance)
	# An arbitrary, deliberately un-round amount of breathing.
	for t in [0.37, 1.9, 4.25, 7.0, 10.6]:
		BreathingIdle.apply_at(skeleton, float(t))
		skeleton.force_update_all_bone_transforms()
	var after := CharacterFactory.fingerprint(instance)
	if before != after:
		_fail("breathing changed the character fingerprint:\n  before %s\n  after  %s\nthe idle must write POSES only — a rest-driven idle would move every character's identity every frame" % [before, after])
		return false
	return true


## 7. The phase is a stable function of the recipe.
func _check_phase_is_deterministic_per_recipe(recipe: Dictionary) -> bool:
	var a := CharacterFactory._idle_phase_for(recipe)
	var b := CharacterFactory._idle_phase_for(recipe.duplicate(true))
	if not is_equal_approx(a, b):
		_fail("the same recipe produced phases %.6f and %.6f — the same character must breathe identically on every boot" % [a, b])
		return false
	if a < 0.0 or a >= BreathingIdle.BREATH_PERIOD:
		_fail("phase %.6f is outside [0, BREATH_PERIOD)" % a)
		return false

	# Different people must not inhale in unison.
	var other := recipe.duplicate(true)
	other["skin"] = "%s-variant" % String(recipe.get("skin", "x"))
	if is_equal_approx(CharacterFactory._idle_phase_for(other), a):
		_fail("two different recipes share phase %.6f — a crowd would breathe in lockstep" % a)
		return false
	return true


## 8. FREEZING PINS A REAL POSE, and the pinned pose is the one asked for (#485).
##
## `frame_capture` freezes every idle before each first-run shot so two runs
## photograph the same body. Two ways that can go wrong, and BOTH pass a test
## that only checks the frames stopped changing:
##
##   * `set_process(false)` alone — the body stops wherever wall-clock left it,
##     so it is stable WITHIN a run and still differs BETWEEN runs. This is the
##     defect, not the fix, and it is the shape a careless simplification takes.
##   * posing at bare `elapsed`, ignoring `phase_offset` — reproducible, but it
##     puts a whole crowd on one phase, undoing the thing `phase_offset` exists
##     for.
##
## Compare the frozen result to a separate, explicit clock sample. Include
## translation so a freeze that only pins angles misses the contract.
func _check_freeze_pins_a_real_pose(recipe: Dictionary) -> bool:
	var subject := CharacterFactory.build(recipe)
	if subject == null:
		_fail("CharacterFactory.build returned null while checking the freeze")
		return false
	add_child(subject)
	var skeleton := CharacterFactory.find_skeleton(subject)
	var idle := subject.get_node_or_null("BreathingIdle") as BreathingIdle
	if skeleton == null or idle == null:
		_fail("the built character has no skeleton or no BreathingIdle — the capture would have nothing to pin")
		subject.queue_free()
		return false

	# Drive it somewhere OTHER than the freeze target first. Without this the
	# body might already be sitting at the expected pose, and a freeze that did
	# nothing at all would satisfy every assertion below. Half a breath period
	# puts the chest in ANTIPHASE, which is the furthest the decoy can be from
	# the target and so the widest margin this law can be given.
	BreathingIdle.apply_at(skeleton,
		idle.phase_offset + BreathingIdle.BREATH_CAPTURE_TIME + BreathingIdle.BREATH_PERIOD * 0.5)
	var before := _posed(skeleton, "spine_02")

	if not idle.freeze_at():
		_fail("freeze_at() reported failure on a healthy rig — the capture would refuse a frame it should have taken")
		subject.queue_free()
		return false
	if idle.is_processing():
		_fail("the idle still processes after freeze_at() — it would keep advancing and the next frame would differ")
		subject.queue_free()
		return false

	var expected := idle.phase_offset + BreathingIdle.BREATH_CAPTURE_TIME
	if not is_equal_approx(idle.current_time(), expected):
		_fail("the capture clock ignored the recipe phase or elapsed time")
		subject.queue_free()
		return false
	var pinned: Array[Transform3D] = []
	for index in skeleton.get_bone_count():
		pinned.append(skeleton.get_bone_pose(index))
	BreathingIdle.apply_at(skeleton, expected)
	for index in skeleton.get_bone_count():
		var want := skeleton.get_bone_pose(index)
		var deviation := 1.0 - absf(pinned[index].basis.get_rotation_quaternion().dot(want.basis.get_rotation_quaternion()))
		if deviation > FREEZE_POSE_EPSILON or pinned[index].origin.distance_to(want.origin) > 0.00001:
			_fail("capture pose differs from the intended phase on %s" % skeleton.get_bone_name(index))
			subject.queue_free()
			return false

	# NON-VACUITY: the assertion above must be capable of failing. The pose it
	# checked has to differ from where the body actually was, or every bone
	# comparison was trivially satisfied and this law proves nothing.
	if _posed(skeleton, "spine_02").distance_to(before) < 1e-6:
		_fail("the freeze target and the pre-freeze pose are indistinguishable — this law cannot fail and proves nothing")
		subject.queue_free()
		return false

	# And the crowd must stay out of step: two recipes with different offsets
	# must freeze to DIFFERENT poses, or the pin has flattened `phase_offset`.
	var other_recipe := recipe.duplicate(true)
	other_recipe["skin"] = "%s-variant" % String(recipe.get("skin", "x"))
	var other_phase := CharacterFactory._idle_phase_for(other_recipe)
	if is_equal_approx(other_phase, idle.phase_offset):
		_fail("the two recipes used for the crowd check share a phase — the check below cannot fail")
		subject.queue_free()
		return false
	var chest := skeleton.find_bone("spine_02")
	var mine := skeleton.get_bone_pose_rotation(chest)
	BreathingIdle.apply_at(skeleton, other_phase + BreathingIdle.BREATH_CAPTURE_TIME)
	if mine.is_equal_approx(skeleton.get_bone_pose_rotation(chest)):
		_fail("two different recipes freeze to the same chest angle — freezing has put the crowd in lockstep")
		subject.queue_free()
		return false

	subject.queue_free()
	return true


## Global POSE origin of a named bone — pose, not rest, because the idle lives
## entirely in pose space and reading rest here would report the still stance
## and pass no matter what the idle did.
func _posed(skeleton: Skeleton3D, bone_name: String) -> Vector3:
	return skeleton.get_bone_global_pose(skeleton.find_bone(bone_name)).origin


func _fail(message: String) -> void:
	_failed = true
	push_error(message)
	print("TEST FAIL — %s" % message)
	get_tree().quit(1)
