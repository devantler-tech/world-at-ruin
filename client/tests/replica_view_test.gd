extends Node
## Replicated entities reach the SCENE TREE (issue #248).
##
## `replica_store_test.gd` proves the table folds the cross-tier stream
## correctly. This proves the other half of #248: that the folded table is
## actually drawn — appearing on enter, tracking on move, removed on leave —
## because a store that is provably right and a scene that is provably empty
## is exactly the state this issue exists to end.
##
## Every assertion reads the REAL scene tree (`get_child_count()`, the node's
## own `position`), never only the view's bookkeeping: a count that agrees
## with itself while nothing is parented would pass a view that draws nothing,
## which is the precise defect under test.
##
## Laws proven, each isolated to one:
##   * enter          — a replicated entity gets a marker, at its position
##   * units          — millimetres convert to metres exactly, Y stays up
##   * move           — a moved entity's marker follows it
##   * leave          — a departed entity's marker leaves the tree in the SAME
##                      frame (a deferred free would keep drawing it)
##   * identity       — an unchanged table reuses marker nodes rather than
##                      rebuilding them every frame
##   * resize         — a radius that changes while replicated resizes the
##                      capsule
##   * capsule fit    — a radius wider than half the nominal height grows the
##                      height, so the mesh keeps the replicated radius
##                      instead of being silently clamped by the engine
##   * empty          — a store with no base snapshot draws nothing
##   * cleared        — a null store (no zone) removes everything
##   * render boundary — a table exactly at the independent marker budget draws
##                       and survives an over-cap update without rebuilding,
##                       then resumes ordinary reconciliation
##   * render cap     — a first oversized but protocol-valid table allocates no
##                      markers
##
## Pure scene-tree work — no socket, no save, no GPU read-back — so it is
## deterministic headless and safe to run locally.
##
## Run: godot --headless --path client res://tests/replica_view_test.tscn

var _failed := false


func _ready() -> void:
	if not _check_enter_and_units():
		return
	if not _check_move_tracks():
		return
	if not _check_leave_removes_immediately():
		return
	if not _check_unchanged_table_reuses_nodes():
		return
	if not _check_radius_resizes():
		return
	if not _check_capsule_fit():
		return
	if not _check_empty_store_draws_nothing():
		return
	if not _check_null_store_clears():
		return
	if not _check_render_cap_accepts_boundary():
		return
	if not _check_render_cap_skips_first_oversized_table():
		return
	if not _check_placement_is_world_absolute():
		return
	if not _check_capture_marker_contract():
		return
	if not _check_known_bodies():
		return
	if not _check_kind_change():
		return
	print("TEST PASS — replicated entities appear, track, resize and leave the scene tree exactly as the store reports them")
	get_tree().quit(0)


## The capture marker is a MACHINE CONTRACT, not a log pleasantry (#325).
##
## CI's frame-capture job parses this line to record, in the evidence artifact,
## whether the published frames contain any replicated entity. If the token or
## the verdict field drifts, the job can no longer tell — and a green capture
## over a world that never populated its replica table goes back to reading as
## evidence for a replication change. Pinned here because the workflow's grep
## cannot defend itself.
func _check_capture_marker_contract() -> bool:
	# An empty table is the only `off` state, so the count alone decides the
	# verdict — including the boundary at one entity, which is what stops a
	# population of exactly one from reading as no population at all.
	for case: Array in [["on", 3], ["on", 1], ["off", 0]]:
		var want: String = case[0]
		var line := ReplicaView.marker(case[1] as int)
		if not line.begins_with(ReplicaView.CAPTURE_MARKER + " "):
			_fail("marker() must start with CAPTURE_MARKER and a space — CI greps for it")
			return false
		# The second whitespace-separated field is what CI reads as the verdict.
		if line.split(" ")[1] != want:
			_fail("marker(%d)'s second field must be exactly '%s' — CI parses it" % [case[1] as int, want])
			return false
		# One line, or the job's exactly-one-distinct-verdict parse sees a
		# second verdict where the prose was meant to be.
		if line.contains("\n"):
			_fail("marker() must be a single line — CI matches it anchored at the start of one")
			return false
	return true


func _fail(message: String) -> void:
	_failed = true
	push_error(message)
	print("TEST FAIL — %s" % message)
	get_tree().quit(1)


## A base snapshot puts two entities on screen at their replicated positions,
## converted from millimetres. Y is deliberately non-zero on one of them: both
## tiers agree Y is up (`server/sim/vec.go`), so an axis swap here would be
## invisible in a flat fixture.
func _check_enter_and_units() -> bool:
	var view := _mounted_view()
	var store := ReplicaStore.new()
	if not _apply(store, StreamFixtureSupport.snapshot_result(10, 1, [
		StreamFixtureSupport.entity(2, 1500, 0, -2500, 300),
		StreamFixtureSupport.entity(3, -750, 1250, 0, 400),
	])):
		return false
	view.sync(store)

	if view.get_child_count() != 2:
		_fail("two replicated entities must put two markers in the tree, found %d" % view.get_child_count())
		return false
	var m2 := view.marker_for(2)
	if m2 == null:
		_fail("entity 2 is replicated but has no marker")
		return false
	if m2.get_parent() != view:
		_fail("marker for entity 2 is not parented under the view")
		return false
	if not _positions_match(m2.position, Vector3(1.5, 0.0, -2.5)):
		_fail("entity 2 at (1500, 0, -2500) mm must draw at (1.5, 0, -2.5) m, got %s" % str(m2.position))
		return false
	var m3 := view.marker_for(3)
	if m3 == null:
		_fail("entity 3 is replicated but has no marker")
		return false
	if not _positions_match(m3.position, Vector3(-0.75, 1.25, 0.0)):
		_fail("entity 3 at (-750, 1250, 0) mm must draw at (-0.75, 1.25, 0) m, got %s" % str(m3.position))
		return false
	var mesh: CapsuleMesh = m2.mesh
	if mesh == null:
		_fail("a marker must carry a capsule mesh, entity 2 has none")
		return false
	if not is_equal_approx(mesh.radius, 0.3):
		_fail("a 300 mm replicated radius must draw at 0.3 m, got %f" % mesh.radius)
		return false
	# Markers are identical in colour, so they share one material rather than
	# allocating an equivalent resource each. Pinned so the sharing is not
	# quietly undone — and asserted non-null, since a marker with no material
	# renders as untextured white rather than the intended stand-in.
	var mesh3: CapsuleMesh = m3.mesh
	if mesh.material == null:
		_fail("a marker must carry a material")
		return false
	if mesh.material != mesh3.material:
		_fail("markers must share one material instance, got two distinct ones")
		return false
	view.free()
	return true


## A moved entity's marker follows it rather than staying where it entered.
func _check_move_tracks() -> bool:
	var view := _mounted_view()
	var store := _based_store()
	if _failed:
		return false
	view.sync(store)
	var before := view.marker_for(2).position
	if not _apply(store, StreamFixtureSupport.delta_result(11, [], [StreamFixtureSupport.entity(2, 9000, 0, 4000, 300)], [])):
		return false
	view.sync(store)

	var marker := view.marker_for(2)
	if marker == null:
		_fail("a moved entity must keep its marker")
		return false
	if not _positions_match(marker.position, Vector3(9.0, 0.0, 4.0)):
		_fail("a marker must follow its entity to (9, 0, 4) m, got %s (was %s)" % [str(marker.position), str(before)])
		return false
	if view.get_child_count() != 2:
		_fail("a move must not change how many markers are drawn, found %d" % view.get_child_count())
		return false
	view.free()
	return true


## A departure leaves the tree in the SAME frame. `queue_free` alone defers to
## the end of the frame, so a caller — and a player — would keep seeing a
## marker for somebody who has already gone.
func _check_leave_removes_immediately() -> bool:
	var view := _mounted_view()
	var store := _based_store()
	if _failed:
		return false
	view.sync(store)
	if not _apply(store, StreamFixtureSupport.delta_result(11, [], [], [2])):
		return false
	view.sync(store)

	if view.marker_for(2) != null:
		_fail("a departed entity must have no marker")
		return false
	if view.get_child_count() != 1:
		_fail("a departure must remove the node from the tree in the same frame, tree still holds %d" % view.get_child_count())
		return false
	if view.marker_for(3) == null:
		_fail("a departure must not disturb the entities that stayed")
		return false
	view.free()
	return true


## Syncing an unchanged table must reuse the marker nodes. Rebuilding them
## every frame would be invisible to a count-based assertion while discarding
## and recreating a node per entity per frame.
func _check_unchanged_table_reuses_nodes() -> bool:
	var view := _mounted_view()
	var store := _based_store()
	if _failed:
		return false
	view.sync(store)
	var first := view.marker_for(2)
	var first_id := first.get_instance_id()
	view.sync(store)

	var second := view.marker_for(2)
	if second == null:
		_fail("re-syncing an unchanged table dropped a marker")
		return false
	if second.get_instance_id() != first_id:
		_fail("re-syncing an unchanged table rebuilt the marker instead of reusing it")
		return false
	if view.get_child_count() != 2:
		_fail("re-syncing an unchanged table changed the tree to %d markers" % view.get_child_count())
		return false
	view.free()
	return true


## The wire carries a radius on every moved entry, so an entity that changes
## size while replicated must not keep the size it entered with.
func _check_radius_resizes() -> bool:
	var view := _mounted_view()
	var store := _based_store()
	if _failed:
		return false
	view.sync(store)
	if not _apply(store, StreamFixtureSupport.delta_result(11, [], [StreamFixtureSupport.entity(2, 100, 0, 0, 550)], [])):
		return false
	view.sync(store)

	var mesh: CapsuleMesh = view.marker_for(2).mesh
	if not is_equal_approx(mesh.radius, 0.55):
		_fail("a radius that changed to 550 mm must resize the capsule to 0.55 m, got %f" % mesh.radius)
		return false
	view.free()
	return true


## Godot clamps a capsule height below 2·radius, which would silently discard
## the replicated radius. The view grows the height instead. The control is
## a radius WIDER than half the nominal height: at the default height the
## clamp does not engage, so a fixture inside it would pass either way.
func _check_capsule_fit() -> bool:
	var view := _mounted_view()
	var store := ReplicaStore.new()
	var wide_mm := int(ReplicaView.MARKER_HEIGHT_M * ReplicaView.MM_PER_M)  # radius = full nominal height
	if not _apply(store, StreamFixtureSupport.snapshot_result(10, 1, [StreamFixtureSupport.entity(2, 0, 0, 0, wide_mm)])):
		return false
	view.sync(store)

	var mesh: CapsuleMesh = view.marker_for(2).mesh
	if not is_equal_approx(mesh.radius, ReplicaView.MARKER_HEIGHT_M):
		_fail("a %d mm radius must survive as %f m, got %f — the engine clamped it" % [wide_mm, ReplicaView.MARKER_HEIGHT_M, mesh.radius])
		return false
	if mesh.height < 2.0 * mesh.radius:
		_fail("capsule height %f is below 2·radius %f — geometrically impossible, the engine will clamp one of them" % [mesh.height, 2.0 * mesh.radius])
		return false
	view.free()
	return true


## Before any base snapshot the table is empty, so nothing is drawn. This is
## the state a client sits in between opening a socket and receiving its join
## snapshot, and the state an unreachable zone stays in forever.
func _check_empty_store_draws_nothing() -> bool:
	var view := _mounted_view()
	view.sync(ReplicaStore.new())

	if view.get_child_count() != 0:
		_fail("a store with no base snapshot must draw nothing, found %d markers" % view.get_child_count())
		return false
	view.free()
	return true


## No zone configured — the view holds nothing rather than leaving the last
## drawn table standing in the world as ghosts.
func _check_null_store_clears() -> bool:
	var view := _mounted_view()
	var store := _based_store()
	if _failed:
		return false
	view.sync(store)
	if view.get_child_count() != 2:
		_fail("fixture did not draw, so the clear below would prove nothing")
		return false
	view.sync(null)

	if view.get_child_count() != 0:
		_fail("a null store must clear the view, tree still holds %d" % view.get_child_count())
		return false
	if view.count() != 0:
		_fail("a null store must clear the view's index too, it still reports %d" % view.count())
		return false
	view.free()
	return true


## The budget is inclusive. A `>=` guard would look equivalent under every
## small fixture and the first-oversized refusal below, but would hide the final
## protocol-valid marker the renderer explicitly budgets for. Once that bounded
## population exists, a one-over-cap update must retain those exact nodes: a
## clear/rebuild cycle at the boundary is the allocation spike this cap prevents.
func _check_render_cap_accepts_boundary() -> bool:
	var view := _mounted_view()
	var store := ReplicaStore.new()
	var entities: Array = []
	for id: int in range(2, ReplicaView.MAX_VISIBLE_ENTITIES + 2):
		entities.append(StreamFixtureSupport.entity(id, id, 0, 0, 300))
	if not _apply(store, StreamFixtureSupport.snapshot_result(10, 1, entities)):
		return false
	view.sync(store)

	var tree_count := view.get_child_count()
	var index_count := view.count()
	if tree_count != ReplicaView.MAX_VISIBLE_ENTITIES or index_count != ReplicaView.MAX_VISIBLE_ENTITIES:
		_fail("a table at the %d-marker render cap must draw every marker, found %d in the tree and %d in the index" % [ReplicaView.MAX_VISIBLE_ENTITIES, tree_count, index_count])
		return false
	var marker_ids: Dictionary = {}
	for id: int in range(2, ReplicaView.MAX_VISIBLE_ENTITIES + 2):
		marker_ids[id] = view.marker_for(id).get_instance_id()

	entities.append(StreamFixtureSupport.entity(ReplicaView.MAX_VISIBLE_ENTITIES + 2, 0, 0, 0, 300))
	store = ReplicaStore.new()
	if not _apply(store, StreamFixtureSupport.snapshot_result(11, 1, entities)):
		return false
	view.sync(store)

	if view.get_child_count() != ReplicaView.MAX_VISIBLE_ENTITIES or view.count() != ReplicaView.MAX_VISIBLE_ENTITIES:
		_fail("a one-over-cap update must retain the last %d-marker population, found %d markers" % [ReplicaView.MAX_VISIBLE_ENTITIES, view.count()])
		return false
	for id: int in range(2, ReplicaView.MAX_VISIBLE_ENTITIES + 2):
		var marker := view.marker_for(id)
		if marker == null or marker.get_instance_id() != marker_ids[id]:
			_fail("a one-over-cap update rebuilt or removed marker %d" % id)
			return false

	var recovered_entities: Array = entities.slice(0, ReplicaView.MAX_VISIBLE_ENTITIES)
	recovered_entities[0] = StreamFixtureSupport.entity(2, 9000, 0, 0, 300)
	store = ReplicaStore.new()
	if not _apply(store, StreamFixtureSupport.snapshot_result(12, 1, recovered_entities)):
		return false
	view.sync(store)
	if not _positions_match(view.marker_for(2).position, Vector3(9.0, 0.0, 0.0)):
		_fail("returning within the render cap must resume position reconciliation")
		return false
	for id: int in range(2, ReplicaView.MAX_VISIBLE_ENTITIES + 2):
		var marker := view.marker_for(id)
		if marker == null or marker.get_instance_id() != marker_ids[id]:
			_fail("returning within the render cap rebuilt or removed marker %d" % id)
			return false
	view.free()
	return true


## The wire cap is a serialization bound, not permission to allocate that many
## scene nodes. Exercise one past the independent render budget (but still far
## below WireCodec.MAX_ENTITIES) before any valid population exists. The view
## must not allocate even one marker from an oversized authoritative table.
func _check_render_cap_skips_first_oversized_table() -> bool:
	var view := _mounted_view()
	var store := ReplicaStore.new()
	var entities: Array = []
	# Observer 1 is intentionally absent: the store correctly refuses snapshots
	# that list the observing player among remote replicas.
	for id: int in range(2, ReplicaView.MAX_VISIBLE_ENTITIES + 3):
		entities.append(StreamFixtureSupport.entity(id, id, 0, 0, 300))
	if not _apply(store, StreamFixtureSupport.snapshot_result(10, 1, entities)):
		return false
	view.sync(store)

	if view.get_child_count() != 0 or view.count() != 0:
		_fail("a first %d-entity table above the %d-marker render cap must allocate nothing, found %d markers" % [store.count(), ReplicaView.MAX_VISIBLE_ENTITIES, view.count()])
		return false
	view.free()
	return true


## The wire carries ABSOLUTE world coordinates, so a marker must land at that
## world point regardless of where its view sits. Placing them as a local
## offset happens to be right today (the view hangs off Main at the origin),
## which is what would keep the bug invisible — so the control gives the view
## a non-identity transform, where local and global placement disagree.
func _check_placement_is_world_absolute() -> bool:
	var view := _mounted_view()
	view.position = Vector3(10.0, 5.0, -3.0)
	var store := ReplicaStore.new()
	if not _apply(store, StreamFixtureSupport.snapshot_result(10, 1, [StreamFixtureSupport.entity(2, 1500, 0, -2500, 300)])):
		return false
	view.sync(store)

	var marker := view.marker_for(2)
	if marker == null:
		_fail("an offset view drew no marker")
		return false
	if not _positions_match(marker.global_position, Vector3(1.5, 0.0, -2.5)):
		_fail("a replicated world position must be absolute: expected global (1.5, 0, -2.5), got %s (view offset by %s)" % [str(marker.global_position), str(view.position)])
		return false
	view.free()
	return true


## A view mounted in the tree, so `get_child_count()` reflects real parenting
## rather than a detached node's bookkeeping.
func _mounted_view() -> ReplicaView:
	var view := ReplicaView.new()
	add_child(view)
	return view


func _apply(store: ReplicaStore, result: Dictionary) -> bool:
	var applied := store.apply(result)
	if applied.get("ok") != true:
		_fail("fixture frame refused by the store (%s) — the assertion under test would fail for the wrong reason" % str(applied))
		return false
	return true


## Positions are exact scalar divides of integers, so an approximate compare
## here is float hygiene, not a tolerance hiding a wrong value.
func _positions_match(got: Vector3, want: Vector3) -> bool:
	return is_equal_approx(got.x, want.x) and is_equal_approx(got.y, want.y) and is_equal_approx(got.z, want.z)


## A store with a known base: observer 1 at tick 10, entities 2 and 3.
func _based_store() -> ReplicaStore:
	var store := ReplicaStore.new()
	if not _apply(store, StreamFixtureSupport.snapshot_result(10, 1, [StreamFixtureSupport.entity(2, 100, 0, 0, 300), StreamFixtureSupport.entity(3, 200, 0, 0, 400)])):
		return null
	return store


func _entity(id: int, kind: int, x: int = 0, radius: int = 300) -> Dictionary:
	var item := StreamFixtureSupport.entity(id, x, 0, 0, radius)
	item["kind"] = kind
	return item


## Count submissions in one colour pass. Headless rendering has no GPU
## counters. Each surface draws once, with no overlays or chained passes.
func _within_budget(body: MeshInstance3D, meshes: int, draws: int, peer: MeshInstance3D = null) -> bool:
	var parts := body.find_children("*", "MeshInstance3D", true, false)
	if body.mesh != null or parts.is_empty() or parts.size() > meshes:
		_fail("%s exceeds its %d mesh budget" % [body.name, meshes])
		return false
	var surfaces := 0
	for part: MeshInstance3D in parts:
		var twin := peer.get_node_or_null(body.get_path_to(part)) as MeshInstance3D if peer != null else null
		for i in part.mesh.get_surface_count():
			var material := part.get_active_material(i)
			if material == null or material.next_pass != null or part.material_overlay != null:
				_fail("%s must use one material pass per surface" % part.name)
				return false
			if peer != null and (twin == null or twin.get_active_material(i) != material):
				_fail("%s created a material per visitor" % part.name)
				return false
			surfaces += 1
	if surfaces > draws:
		_fail("%s exceeds its %d draw or material budget" % [body.name, draws])
		return false
	return true


## Move only the camera. The same two players should change detail together
## without waiting for another movement packet or swapping their rigs.
func _check_distance(view: ReplicaView, store: ReplicaStore, rig: Skeleton3D, peer: Skeleton3D) -> bool:
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	add_child(camera)
	camera.make_current()
	var height := camera.get_viewport().get_visible_rect().size.y
	var skin := CharacterFactory.find_skinned_mesh(rig)
	var other := CharacterFactory.find_skinned_mesh(peer)
	var full := skin.mesh
	var hide := skin.find_blend_shape_by_name("equip_hide_shirt_ragged")
	var weight := skin.get_blend_shape_value(hide)
	var previous := (full as ArrayMesh).surface_get_array_len(0)
	for pixels: float in [60.0, 40.0, 25.0, 15.0]:
		camera.size = height / pixels
		view.sync(store)
		var vertices := (skin.mesh as ArrayMesh).surface_get_array_len(0)
		if skin.mesh != other.mesh or vertices <= 0 or vertices >= previous:
			_fail("visitors must share progressively smaller vertex buffers")
			return false
		previous = vertices
		if not _within_budget(view.marker_for(2), 4, 5, view.marker_for(4)):
			return false
	var far := skin.mesh
	camera.size = height / 17.4
	view.sync(store)
	if skin.mesh != far:
		_fail("small camera changes at the boundary must not flicker between levels")
		return false
	camera.size = height / 120.0
	view.sync(store)
	camera.free()
	if skin.mesh != full or skin.get_blend_shape_value(hide) != weight:
		_fail("approaching the camera must restore the original fitted skin")
		return false
	return true


func _check_known_bodies() -> bool:
	var view := _mounted_view()
	view.ground_height_provider = func(x: float, z: float) -> float: return x + z + 1.0
	var store := ReplicaStore.new()
	view.sync(store) # A real first frame at tick zero must still draw.
	var player := _entity(2, WireCodec.ENTITY_PLAYER)
	var hound := _entity(3, WireCodec.ENTITY_CREATURE)
	var other := _entity(4, WireCodec.ENTITY_PLAYER, 500)
	if not _apply(store, StreamFixtureSupport.snapshot_result(0, 1, [player, hound, other])):
		return false
	view.sync(store)
	var person := view.marker_for(2)
	var dog := view.marker_for(3)
	var body := CharacterFactory.find_skeleton(person)
	var animal := CreatureFactory.find_skeleton(dog)
	var peer := CharacterFactory.find_skeleton(view.marker_for(4))
	if view.count() != 3 or body == null or peer == null or animal == null or person.mesh != null or dog.mesh != null:
		_fail("known kinds must draw only their kits at the first tick")
		return false
	if body.find_bone("thigh_l") < 0 or animal.find_bone("leg_fl_upper") < 0:
		_fail("the server's kind, even at equal radii, must choose human legs or hound paws")
		return false
	if not _within_budget(person, 4, 5, view.marker_for(4)) or not _within_budget(dog, 1, 2):
		return false
	if not _check_distance(view, store, body, peer):
		return false
	for part in ["shirt_ragged", "pants_wool", "shoes_cloth"]:
		var garment := body.get_node_or_null(CharacterFactory.EQUIP_PREFIX + part) as MeshInstance3D
		var second := peer.get_node_or_null(CharacterFactory.EQUIP_PREFIX + part) as MeshInstance3D
		if garment == null or not garment.is_visible_in_tree() or second == null or garment.mesh != second.mesh:
			_fail("both people must wear shared starter geometry for %s" % part)
			return false
	if peer == body or CharacterFactory.find_skinned_mesh(body).mesh != CharacterFactory.find_skinned_mesh(peer).mesh:
		_fail("people must share their mesh but own distinct skeletons")
		return false
	var thigh := body.find_bone("thigh_l")
	var foreleg := animal.find_bone("leg_fl_upper")
	var standing := body.get_bone_pose_rotation(thigh)
	var peer_standing := peer.get_bone_pose_rotation(thigh)
	var paw := animal.get_bone_pose_rotation(foreleg)
	var size := animal.global_basis.get_scale()
	player.x = 200
	hound.x = 200
	hound.radius = 600
	if not _apply(store, StreamFixtureSupport.delta_result(1, [], [player, hound], [])):
		return false
	view.sync(store)
	var at := Vector3(0.2, 0, 0)
	if view.marker_for(2) != person or view.marker_for(3) != dog or dog.global_position != at or person.global_position != at:
		_fail("a move must keep both anchors at the exact replicated point")
		return false
	if not is_equal_approx(animal.global_position.y, 1.2) or not is_equal_approx(body.global_position.y, 1.2):
		_fail("only the drawn models should follow the predicted ground height")
		return false
	if not animal.global_basis.get_scale().is_equal_approx(2.0 * size):
		_fail("doubling a creature's radius must double its size on every axis")
		return false
	if not body.global_basis.z.is_equal_approx(Vector3.RIGHT) or not animal.global_basis.z.normalized().is_equal_approx(Vector3.LEFT):
		_fail("both kits must face the replicated travel direction")
		return false
	var stride := body.get_bone_pose_rotation(thigh)
	var trot := animal.get_bone_pose_rotation(foreleg)
	if stride.is_equal_approx(standing) or trot.is_equal_approx(paw) or not peer.get_bone_pose_rotation(thigh).is_equal_approx(peer_standing):
		_fail("only moving replicas should step")
		return false
	view.sync(store)
	if not body.get_bone_pose_rotation(thigh).is_equal_approx(stride) or not animal.get_bone_pose_rotation(foreleg).is_equal_approx(trot):
		_fail("a render poll between packets must not advance or end the gait")
		return false
	hound.y = 750
	if not _apply(store, StreamFixtureSupport.delta_result(2, [], [hound], [])):
		return false
	view.sync(store)
	if not animal.get_bone_pose_rotation(foreleg).is_equal_approx(paw):
		_fail("a frame without horizontal travel must stop the hound")
		return false
	# A human can settle over several packets. Compare the gait phase and
	# actual joints, since even two standing bodies have distinct idle clocks.
	for tick in range(3, 24):
		if not _apply(store, StreamFixtureSupport.delta_result(tick, [], [], [])):
			return false
		view.sync(store)
	var walk: WalkLocomotion
	for child in person.get_children():
		if child is WalkLocomotion:
			walk = child
	if walk == null or not is_zero_approx(float(walk.get("_phase"))) \
			or body.get_bone_pose_rotation(thigh).is_equal_approx(stride):
		_fail("the replica held its last step through a stationary packet sequence")
		return false
	if not is_equal_approx(animal.global_position.y, 0.75):
		_fail("a replicated nonzero height must override the flat trial ground")
		return false
	view.free()
	return true


func _check_kind_change() -> bool:
	var view := _mounted_view()
	var store := ReplicaStore.new()
	var hound := _entity(2, WireCodec.ENTITY_CREATURE)
	if not _apply(store, StreamFixtureSupport.snapshot_result(1, 1, [hound])):
		return false
	view.sync(store)
	var previous := view.marker_for(2)
	var future := _entity(2, 255, 750, 450)
	if not _apply(store, StreamFixtureSupport.delta_result(2, [], [future], [])):
		return false
	view.sync(store)
	var marker := view.marker_for(2)
	if previous.is_inside_tree() or view.count() != 1 or marker == null or marker.mesh is not CapsuleMesh:
		_fail("an unrecognised kind replacing a hound must show only a neutral marker")
		return false
	if not is_equal_approx(marker.mesh.radius, 0.45) or not is_equal_approx(marker.position.x, 0.75):
		_fail("an unknown kind must retain its authoritative position and radius")
		return false
	if not _apply(store, StreamFixtureSupport.snapshot_result(3, 1, [hound])):
		return false
	view.sync(store)
	if marker.is_inside_tree() or CreatureFactory.find_skeleton(view.marker_for(2)) == null:
		_fail("a resync with a known kind must restore the correct body")
		return false
	var overflow := [future]
	for id in range(3, ReplicaView.MAX_VISIBLE_ENTITIES + 3):
		overflow.append(_entity(id, 255))
	if not _apply(store, StreamFixtureSupport.snapshot_result(4, 1, overflow)):
		return false
	view.sync(store)
	if view.marker_for(2).is_visible_in_tree():
		_fail("an oversized update must never leave the old hound visible for an unknown kind")
		return false
	if not _apply(store, StreamFixtureSupport.snapshot_result(5, 1, [hound])):
		return false
	view.sync(store)
	if not view.marker_for(2).is_visible_in_tree():
		_fail("a bounded resync must restore the retained body")
		return false
	view.sync(null)
	if view.get_child_count() != 0:
		_fail("losing the store must detach the body immediately")
		return false
	view.free()
	return true
