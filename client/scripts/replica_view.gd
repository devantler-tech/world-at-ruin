class_name ReplicaView
extends Node3D

## Puts the replicated entity table on screen (#248, #1620).
##
## The zone supplies the kind. Scripted creatures wear the ash hound kit.
## A remote player's real appearance is not on the wire yet (#123), so every
## remote player wears one neutral body with starter clothes. Unknown kinds
## and older frames without a kind keep the neutral capsule. Never guess a
## body from an id, a radius or a local character save.
##
## ## Units
##
## The wire speaks integer millimetres on both tiers, and both agree Y is up
## (`server/sim/vec.go`), so the mapping into Godot metres is a scalar divide
## with no axis swap. Height is NOT replicated — the wire carries a radius
## only. Hounds grow with that radius. People retain the kit's height.
##
## ## Where this may be parented
##
## Under `Main`, NEVER under `WorldGen`. `world_gen_determinism_test`
## fingerprints every `Node3D` descendant of `WorldGen`, so markers there
## would move the world golden every time somebody connected; worse, a
## scriptless `Node3D` container under `WorldGen` is misread as a ruin site by
## `_ruin_sites()` / `_foliage_keep_outs()`. Both traps are recorded from
## #211.
##
## The view needs neither a socket nor GPU read-back to test headlessly.

const ReplicaBody := preload("res://scripts/replica_body.gd")

## Millimetres per metre — the wire's unit against Godot's.
const MM_PER_M := 1000.0

## Nominal fallback height in metres, caps included.
const MARKER_HEIGHT_M := 1.8

## A protocol-valid table may contain far more entities than the renderer can
## safely expand into scene nodes. Keep that serialization ceiling separate
## from this deliberately conservative scene-tree budget.
const MAX_VISIBLE_ENTITIES := 512

## A quiet zone can skip empty deltas. Allow inter-packet gaps before
## standing down any legs left mid-stride by the last moving frame.
const STILL_AFTER_SEC := 0.2

## Flat stand-in colour. Deliberately readable against the Reach's ash palette
## without reading as authored art.
const MARKER_COLOR := Color(0.62, 0.78, 0.9)

## CI's frame-capture job greps the capture log for this to learn whether the
## frames it is about to publish contain any replicated entity at all. The
## token lives here, beside the view that draws them, so the string the
## workflow parses and the string the capture prints cannot drift apart.
##
## The gate this closes is CONFIGURATION, not hardware (#325). A capture boots
## the client with no reachable zone, so `ReplicaStore` stays empty and
## `ReplicaView` correctly draws nothing — and the published frames are then
## byte-comparable to a build without replication at all. Without this verdict
## a reviewer of a replication-visual change cannot tell evidence of the change
## from evidence of its absence, which is #231's shape with a different gate.
## `replica_view_test` pins both states.
const CAPTURE_MARKER := "REPLICATION"

## The exact line the frame capture prints for a replication verdict.
##
## The SECOND whitespace-separated field is the machine-readable verdict — `on`
## or `off` — and the remainder is for a human reading the log. CI parses that
## second field, so it is a contract, not prose.
##
## Takes the count alone rather than a count and a flag: "populated" IS
## `entities > 0` here, and a separate bool would make `on` with zero entities
## representable — a line claiming a population the frames cannot contain. That
## differs from [method HollowFog.marker], whose flag is genuinely independent
## of its count.
static func marker(entities: int) -> String:
	if entities > 0:
		return "%s on — %d replicated entities in the captured frames" % [CAPTURE_MARKER, entities]
	return "%s off — no zone populated the replica table; these frames contain no replicated entity" % CAPTURE_MARKER


## id -> MeshInstance3D. The view's own index, never derived from child names:
## duplicate `add_child` names uniquify by native CLASS (`@Node3D@N`), so a
## name-based lookup silently finds one marker out of many (recorded on #282).
var _markers: Dictionary = {}
var ground_height_provider: Callable
var _player_scene: PackedScene
var _detail := preload("res://scripts/replica_detail.gd").new()
var _last_store: ReplicaStore
var _last_tick := -1
var _quiet_sec := 0.0

## Shared by every marker — see [method _shared_material].
static var _marker_material: StandardMaterial3D = null


## Reconcile the drawn markers against `store`, which is the table
## `ZoneConnection` folds frames into. Safe and cheap to call every frame:
## an unchanged table needs no new nodes or copies of entity state.
##
## A null store — no zone configured — clears the view rather than leaving
## whatever was last drawn on screen, so a dropped link cannot leave ghosts
## standing in the world.
func sync(store: ReplicaStore) -> void:
	if store == null or not store.has_base():
		_clear()
		return
	# Polling can outpace the zone. Do not copy the table or end a stride
	# between packets. A new store can start at exactly the previous tick.
	if store == _last_store and store.tick() == _last_tick:
		if _player_scene != null:
			_detail.refresh(get_viewport(), _markers, false)
		if _quiet_sec < STILL_AFTER_SEC:
			_quiet_sec += get_process_delta_time()
		if _quiet_sec >= STILL_AFTER_SEC:
			for marker: ReplicaBody in _markers.values():
				marker.stand(get_process_delta_time())
		return
	_quiet_sec = 0.0
	var ticks := maxi(1, store.tick() - _last_tick) if store == _last_store else 1
	_last_store = store
	_last_tick = store.tick()
	# Check the O(1) table count before ids() copies and sorts the keys, and
	# before a single MeshInstance3D or CapsuleMesh can be allocated. Retain the
	# last valid bounded population while the authoritative table is oversized:
	# selecting a partial set would misrepresent that table, while clearing here
	# would turn a 512/513 oscillation into a 512-node free/rebuild loop.
	if store.count() > MAX_VISIBLE_ENTITIES:
		# A retained body could now be a different or unknown kind. Keep
		# its resources, but never show an obsolete person or creature.
		for marker: ReplicaBody in _markers.values():
			if marker.kind != WireCodec.ENTITY_UNKNOWN:
				marker.hide()
		return
	var live: Dictionary = {}
	for id: int in store.ids():
		var e: Dictionary = store.entity(id)
		if e.is_empty():
			# Unreachable while `ids()` and `entity()` read the same table, which
			# is the store's contract today. Kept as a guard against a future
			# where they stop sharing a source, rather than as a case that can
			# fire now — skipping beats drawing a marker at a default position.
			continue
		live[id] = true
		var radius_m := float(e["radius"]) / MM_PER_M
		# A point capsule still needs a visible body and a nonsingular scale.
		if radius_m <= 0.0:
			radius_m = ReplicaBody.HOUND_RADIUS_M
		var kind := int(e.get("kind", WireCodec.ENTITY_UNKNOWN))
		if kind not in [WireCodec.ENTITY_CREATURE, WireCodec.ENTITY_PLAYER]:
			kind = WireCodec.ENTITY_UNKNOWN
		var marker: ReplicaBody = _markers.get(id)
		if marker != null and marker.kind != kind:
			_free_marker(id)
			marker = null
		var entering := marker == null
		if marker == null:
			marker = _make_marker(id, radius_m, kind)
			add_child(marker)
			_markers[id] = marker
		elif marker.mesh != null:
			_apply_radius(marker, radius_m)
		else:
			marker.show()
		# GLOBAL, not local: the wire carries absolute world coordinates, so
		# placing them as a local offset is correct only while every ancestor
		# sits at identity. It does today — the view hangs off Main at the
		# origin — which is exactly what makes the bug latent rather than
		# visible, so pin the intent here instead of relying on that.
		var at := Vector3(
			float(e["x"]) / MM_PER_M,
			float(e["y"]) / MM_PER_M,
			float(e["z"]) / MM_PER_M,
		)
		marker.place(at, radius_m, ground_height_provider, entering, float(ticks) / GroundStep.TICK_HZ)
	for id: Variant in _markers.keys():
		if not live.has(id):
			_free_marker(id as int)
	if _player_scene != null:
		_detail.refresh(get_viewport(), _markers, true)


## Number of markers currently drawn.
func count() -> int:
	return _markers.size()


## The marker drawn for `id`, or null when that entity is not replicated.
## Exposed so a test can assert what is actually in the tree rather than a
## bookkeeping number that could agree with itself while the scene stayed
## empty.
func marker_for(id: int) -> MeshInstance3D:
	return _markers.get(id)


func _make_marker(id: int, radius_m: float, kind: int) -> ReplicaBody:
	var marker := ReplicaBody.new()
	# Names uniquify on collision, so this is a debugging aid only — every
	# lookup goes through `_markers`.
	marker.name = "Replica%d" % id
	marker.kind = kind
	if kind != WireCodec.ENTITY_UNKNOWN:
		if kind == WireCodec.ENTITY_PLAYER and _player_scene == null:
			_player_scene = ReplicaBody.dressed_player()
		marker.dress(_player_scene, id)
		return marker
	var mesh := CapsuleMesh.new()
	mesh.radius = radius_m
	# Sets the height too, so assigning MARKER_HEIGHT_M here as well would be
	# immediately overwritten — and would invite changing one and missing the other.
	_fit_capsule(mesh, radius_m)
	# Unknown and untyped entities share the same fallback material.
	mesh.material = _shared_material()
	marker.mesh = mesh
	return marker


## The one material every marker uses. Built on first need rather than at load
## so the class stays free of scene-tree and resource work at parse time.
static func _shared_material() -> StandardMaterial3D:
	if _marker_material == null:
		_marker_material = StandardMaterial3D.new()
		_marker_material.albedo_color = MARKER_COLOR
	return _marker_material


func _apply_radius(marker: MeshInstance3D, radius_m: float) -> void:
	# The wire carries a radius on every moved entry too, so an entity that
	# changes size while replicated must not keep the size it entered with.
	var mesh: CapsuleMesh = marker.mesh
	if is_equal_approx(mesh.radius, radius_m):
		return
	mesh.radius = radius_m
	_fit_capsule(mesh, radius_m)


## Godot's capsule height INCLUDES both hemispherical caps, so a height below
## 2·radius is geometrically impossible and the engine silently clamps it.
## Growing the height instead keeps a wide entity a capsule rather than
## letting it become a sphere whose radius no longer matches the replicated
## one.
func _fit_capsule(mesh: CapsuleMesh, radius_m: float) -> void:
	mesh.height = maxf(MARKER_HEIGHT_M, 2.0 * radius_m)


func _clear() -> void:
	_last_store = null
	for id: Variant in _markers.keys():
		_free_marker(id as int)


## Detach before freeing. `queue_free` alone defers removal to the end of the
## frame, so the tree would still hold a marker for an entity that has left
## for the rest of that frame — visible to a caller, and to a test, as a
## departure that did not happen.
func _free_marker(id: int) -> void:
	var marker: MeshInstance3D = _markers[id]
	remove_child(marker)
	marker.queue_free()
	_markers.erase(id)
