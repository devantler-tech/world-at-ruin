extends RefCounted
## Read-only witnesses for the first walk. Neither a matching file nor a
## picture of the cave proves the new process actually wore the saved outfit
## and restored the return point.


func snapshot(game: Node, step: String = "") -> Dictionary:
	var player := game.get_node("Wanderer") as Player
	var world := game.get_node("World") as WorldGen
	var creator := game.get("_creator") as CharacterCreator
	var point := "unknown"
	if player.spawn_point.is_equal_approx(world.cave_spawn_point()):
		point = "starter_cave"
	elif player.spawn_point.is_equal_approx(world.shrine_respawn_point()):
		point = "wardens_shrine"
	var state := {
		"creating": creator != null,
		"blocked": game.get("_save_blocked"),
		"discoveries": game.get("_discovery").discovered(),
		"reward_claims": game.get("_exploration_rewards").claimed(),
		"return_point": point,
		"quests": game.get("_quest_log").snapshot(),
		"mastery": game.get("_mastery").snapshot(),
		"session_outfit": player.wardrobe,
	}
	if creator != null:
		# Match the exact representation CharacterStore promises on Apply.
		state.preview_sha256 = JSON.stringify(creator._recipe, "  ", true, true).sha256_text()
	# Keep CPU skinning out of timed play. Compare the actual assembled
	# skeleton, morphs, skin and clothes once per interruption and reload.
	if step == "restart" or step == OS.get_environment("WAR_WALK_STOP"):
		state.body = CharacterFactory.fingerprint(player._character_body)
	return state
