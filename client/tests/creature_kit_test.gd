extends Node
## Regression test for the creature kit (creature system pilot, issue #24):
## the committed ash-hound GLB must match its committed structural contract
## (ash_hound_report.txt), morph composition must be deterministic, and every
## shape that ever shipped must still be present.
##  1. The kit loads; it carries a Skeleton3D with the contracted bone count
##     and a skinned body mesh.
##  2. Morph shapes: exactly the contracted names, in order (recipes key on
##     these names forever — the no-resets law), and every shipped shape
##     (tests/data/shipped_creature_shapes.txt) is still present.
##  3. CPU morph mix (base + Σ w·delta) with fixed weights ⇒ identical
##     fingerprint twice; different weights ⇒ different; all-zero ⇒ the base.
##
## Run: godot --headless --path client res://tests/creature_kit_test.tscn

const KIT_SCENE := "res://assets/characters/creature_kit/ash_hound.glb"
const KIT_REPORT := "res://assets/characters/creature_kit/ash_hound_report.txt"
const SHIPPED_SHAPES := "res://tests/data/shipped_creature_shapes.txt"

const WEIGHTS_A := { "body_heavy": 0.8, "legs_long": 0.6, "tail_high": 0.4 }
const WEIGHTS_B := { "body_gaunt": 0.9, "snout_long": 1.0, "ears_alert": 0.5 }


func _ready() -> void:
	var result := KitTestSupport.check_contract(
		KIT_SCENE, KIT_REPORT, "morph", WEIGHTS_A, WEIGHTS_B, SHIPPED_SHAPES,
	)
	KitTestSupport.report_result(
		get_tree(), result, "TEST PASS — ash hound kit v%s, %s bones, %d morphs, mix=%s",
	)
