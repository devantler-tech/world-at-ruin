extends Node
## Regression test for the humanoid kit (character system stage 1, issue #24):
## the committed kit GLB must match its committed structural contract
## (kit_report.txt), and morph composition must be deterministic.
##  1. The kit loads; it carries a Skeleton3D with the contracted bone count
##     and a skinned body mesh.
##  2. Blend shapes: exactly the contracted names, in order (recipes key on
##     these names forever — the no-resets law).
##  3. CPU morph mix (base + Σ w·delta) with fixed weights ⇒ identical
##     fingerprint twice; different weights ⇒ different fingerprint; all-zero
##     weights ⇒ the base geometry.
##
## Run: godot --headless --path client res://tests/humanoid_kit_test.tscn

const KIT_SCENE := "res://assets/characters/humanoid_kit/humanoid_base.glb"
const KIT_REPORT := "res://assets/characters/humanoid_kit/kit_report.txt"

const WEIGHTS_A := { "torso_vshape": 0.8, "arms_muscle": 0.6, "belly": -0.3, "head_square": 0.5 }
const WEIGHTS_B := { "torso_vshape": 0.2, "legs_heavy": 0.9, "nose_hump": 1.0 }


func _ready() -> void:
	var result := KitTestSupport.check_contract(
		KIT_SCENE, KIT_REPORT, "blend shape", WEIGHTS_A, WEIGHTS_B,
	)
	KitTestSupport.report_result(
		get_tree(), result, "TEST PASS — kit v%s, %s bones, %d shapes, mix=%s",
	)
