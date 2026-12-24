class_name HollowFog
## Deterministic placement of local ash pools in the terrain's hollows (#211).
##
## The froxel volumetrics enabled by #158 are uniform: the same density
## everywhere, so a hollow holds no more ash than a ridgeline and the air reads
## placeless. This library picks the places where ash would actually gather —
## ground that sits below its own surroundings — so [FogVolume] nodes can
## thicken the air there while the rest of the Reach keeps the tuned baseline.
##
## PURE and RNG-FREE by construction: every decision comes from sampling the
## already-baked height field through the caller's sampler. It draws from no
## random stream at all, shared or local, so it cannot shift the draw order
## that the worldgen and foliage goldens pin (the #109 oracle lesson — an
## unmirrored ordering change reads as a phantom divergence downstream).
##
## Placement is computed on every boot, including where the #158 probe answers
## no; only the *rendering* is gated. That keeps the property testable under
## `--headless`, where volumetrics never initialise and a FogVolume would
## contribute no pixels to read back.

const FIELD_SHADER: Shader = preload("res://shaders/hollow_fog_field.gdshader")
## Metres per radian of the field's primary band. A full primary wave is about
## 15.7 m, so more than two pockets cross a 36 m pool. The first GPU draft used
## one wave per pool and still read as a basin-sized dimmer from inside.
const FIELD_WAVELENGTH := 2.5
## Crosswind scale, in metres per radian. Deliberately different from the
## primary scale so a pool is mottled across the wind rather than striped.
const FIELD_CROSS_WAVELENGTH := 1.7
## Metres per second at which the whole static density pattern travels.
const FIELD_SPEED := 1.08
## Maximum fractional departure from the pool's placed density. The four
## harmonics are normalised to [-1, 1], so density stays in [0.48, 1.52] of the
## tuned placement and never blinks out.
const FIELD_SWING := 0.52




## Whether pools should actually be BUILT this boot.
##
## One condition now, and it is a hardware fact rather than a player choice.
## #211 shipped these pools behind an opt-in flag (`WAR_HOLLOW_FOG`) for a
## stated reason: the ash had no second-order life — it did not drift and did
## not answer the wind — and AGENTS.md names exactly that ("no wind or sway") as
## a placeholder tell that keeps player-facing work default-off. #233 gave it
## drift, so the reason expired and the flag went with it. A release flag is
## short-lived by contract; leaving one that has done its job is flag debt.
##
## Kept as a pure function so both states stay testable where no GPU exists.
static func should_build(volumetrics_on: bool) -> bool:
	return volumetrics_on


## Leading token of the line main.gd prints once the build decision is made
## (#232), parsed by CI's frame-capture job exactly like Volumetrics'.
##
## This marker survives the flag's retirement, and is still not redundant with
## the volumetrics one. The two answer different questions: the volumetrics
## verdict says the froxel pass is running, this says pools were actually built
## into THIS world. They can still disagree — a terrain that offers no hollow
## deep enough to clear [constant MIN_RELIEF] renders volumetrics with zero
## pools — so a capture job reading only the GPU verdict would claim the frames
## show pooling when they cannot. Two facts, two markers.
const CAPTURE_MARKER := "HOLLOW FOG"

## The exact line main.gd prints for a build decision. As with Volumetrics, the
## SECOND whitespace-separated field is the machine-readable verdict, `on` or
## `off`; the rest is for a human reading the log.
static func marker(built: bool, volumetrics_on: bool, pools: int) -> String:
	if built:
		return "%s on — %d ash pools with spatial field drift" % [CAPTURE_MARKER, pools]
	var reason: String = (
		"volumetrics unavailable" if not volumetrics_on
		else "no hollow clears the relief threshold"
	)
	return "%s off — %s (%d pools placed, not built)" % [
		CAPTURE_MARKER, reason, pools
	]


## Edge inset, in metres. Candidates never sit near the world edge, where the
## surrounding ring would sample outside the terrain and the relief measure
## would be reading absent ground rather than a hollow.
const EDGE_INSET := 24.0
## Spacing of the candidate lattice, in metres. Coarse: this is looking for
## basin-scale relief, not surface roughness.
const CANDIDATE_STEP := 8.0
## Radius of the ring sampled around a candidate to establish what "the
## surroundings" are, in metres. Sized to the basin scale the low-frequency
## terrain noise produces, not to the grid step.
const RING_RADIUS := 14.0
## Number of samples taken around that ring. Enough that a single spur or gully
## cutting the ring cannot dominate the mean.
const RING_SAMPLES := 12
## Minimum relief (metres the ground sits below its ring mean) for a candidate
## to count as a hollow at all. Below this the terrain is merely undulating,
## and thickening the air there would just restore the uniformity #211 is
## about. Calibrated against HEIGHT_AMP 7.0: a real basin clears this easily.
const MIN_RELIEF := 0.9
## Minimum distance between two placed volumes, in metres. This MUST stay
## comfortably above twice POOL_RADIUS, and that is not a stylistic preference:
## fog volumes composite by adding optical depth, so two overlapping pools do
## not read as two pools — they read as one sheet at double density. The first
## tuning of this change had 44 m-wide pools only 30 m apart and turned the
## whole near field into a flat haze that swallowed the ruin pillars and the
## ground debris. Disjoint pools are what make pooling legible as pooling.
const MIN_SEPARATION := 46.0
## Hard cap on placed volumes. Volumetric fog is a per-froxel cost; a handful
## of large pools is the visual goal anyway, and the cap keeps the cost bounded
## no matter what a future terrain seed does.
const MAX_VOLUMES := 6
## Horizontal radius of a pool, in metres. Wide enough that the density
## gradient is felt while walking in rather than crossed in one step, but held
## below MIN_SEPARATION / 2 so pools never merge (see MIN_SEPARATION).
const POOL_RADIUS := 18.0
## Vertical thickness of a pool, in metres. Shallow relative to its width: ash
## settling in a basin is a layer, not a sphere. Kept low deliberately — a tall
## volume fogs the player's own eye level instead of being something they look
## down into, which is what made the first tuning read as a wall of haze.
const POOL_HEIGHT := 6.0
## How far the pool's centre sits above the hollow floor, as a fraction of
## POOL_HEIGHT. Slightly under half, so the densest part hugs the ground.
const POOL_LIFT_FRACTION := 0.38
## Core density before the rim and height fades. The fog shader keeps this
## mean at a fixed point while the ash moves through it.
const POOL_DENSITY := 1.2
## The shipped outdoor hollows measure roughly 2.6–2.9 m of relief. Scaling
## against 3 m keeps shallower hollows lighter without clamping them together.
const FULL_DENSITY_RELIEF := 3.0


## Every ash pool this terrain calls for, deepest hollow first.
##
## [param height_sampler] takes (x: float, z: float) and returns the surface
## height there, or [param no_ground] outside the terrain — i.e. exactly
## [method WorldGen.surface_height_at]. [param world_size] is the terrain edge
## length in metres.
##
## [param keep_out] takes (x, z) and returns true where a candidate must be
## refused — in the shipped world, [method WorldGen.cave_protects]. This is not
## optional polish: the height field is deliberately DEPRESSED beneath the
## starter-cave massif, so the buried skirt reads as by far the deepest hollow
## in the world (7.6 m against 2.9 m for the deepest real basin). Without this
## filter the densest pool in the Reach lands inside the starter cave, taking a
## slot from the landscape and fogging an interior whose darkness is designed.
##
## Each entry: `pos` (Vector3, the pool centre in world space), `extents`
## (Vector3, half-sizes), `density` (float, added core density), `relief`
## (float, metres below the surroundings — the reason it was chosen).
static func place(
	height_sampler: Callable, world_size: float, no_ground: float, keep_out: Callable
) -> Array[Dictionary]:
	var candidates := _survey(height_sampler, world_size, no_ground, keep_out)
	# Deepest first, then a total order on position so that two candidates of
	# equal relief can never swap between runs (float equality is reachable
	# here: a symmetric basin yields mirrored samples).
	# Sort on QUANTISED relief compared exactly, never is_equal_approx: an
	# approximate equality is not transitive (a~b and b~c while a!~c), so a
	# comparator built on it is not a total order and sort_custom may order
	# three close candidates inconsistently — which the greedy separation pass
	# and the six-pool cap then turn into different placements. Quantising to
	# millimetres and comparing exactly gives a real total order while still
	# absorbing platform float noise, the same trick the goldens use.
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra := roundi(float(a["relief"]) * 1000.0)
		var rb := roundi(float(b["relief"]) * 1000.0)
		if ra != rb:
			return ra > rb
		var ax := roundi(float(a["x"]) * 1000.0)
		var bx := roundi(float(b["x"]) * 1000.0)
		if ax != bx:
			return ax < bx
		return roundi(float(a["z"]) * 1000.0) < roundi(float(b["z"]) * 1000.0)
	)
	var placed: Array[Dictionary] = []
	for cand: Dictionary in candidates:
		if placed.size() >= MAX_VOLUMES:
			break
		if _too_close(placed, cand["x"], cand["z"]):
			continue
		placed.append(_pool(cand))
	return placed


## Candidate hollows: lattice points whose ground sits at least MIN_RELIEF
## below the mean of the ring around them. Points whose ring leaves the terrain
## are discarded rather than clamped — a half-sampled ring measures the world
## edge, not a basin.
static func _survey(
	height_sampler: Callable, world_size: float, no_ground: float, keep_out: Callable
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var limit := world_size / 2.0 - EDGE_INSET
	var x := -limit
	while x <= limit:
		var z := -limit
		while z <= limit:
			if keep_out.call(x, z):
				z += CANDIDATE_STEP
				continue
			var centre: float = height_sampler.call(x, z)
			if centre <= no_ground:
				z += CANDIDATE_STEP
				continue
			var ring := _ring_mean(height_sampler, x, z, no_ground)
			if is_nan(ring):
				z += CANDIDATE_STEP
				continue
			var relief := ring - centre
			if relief >= MIN_RELIEF:
				out.append({"x": x, "z": z, "floor": centre, "relief": relief})
			z += CANDIDATE_STEP
		x += CANDIDATE_STEP
	return out


## Mean surface height on the ring around (x, z), or NAN if any sample falls
## outside the terrain.
static func _ring_mean(height_sampler: Callable, x: float, z: float, no_ground: float) -> float:
	var total := 0.0
	for i in RING_SAMPLES:
		var angle := TAU * float(i) / float(RING_SAMPLES)
		var h: float = height_sampler.call(
			x + cos(angle) * RING_RADIUS,
			z + sin(angle) * RING_RADIUS
		)
		if h <= no_ground:
			return NAN
		total += h
	return total / float(RING_SAMPLES)


static func _too_close(placed: Array[Dictionary], x: float, z: float) -> bool:
	for p: Dictionary in placed:
		var pos: Vector3 = p["pos"]
		if Vector2(pos.x - x, pos.z - z).length() < MIN_SEPARATION:
			return true
	return false


## A candidate turned into a pool: centred just above the hollow floor, with
## density scaled by how deep the hollow actually is.
static func _pool(cand: Dictionary) -> Dictionary:
	var relief: float = cand["relief"]
	var scale := clampf(relief / FULL_DENSITY_RELIEF, 0.0, 1.0)
	return {
		"pos": Vector3(
			cand["x"],
			float(cand["floor"]) + POOL_HEIGHT * POOL_LIFT_FRACTION,
			cand["z"]
		),
		"extents": Vector3(POOL_RADIUS, POOL_HEIGHT / 2.0, POOL_RADIUS),
		"density": POOL_DENSITY * scale,
		"relief": relief,
	}


## Builds the renderable node for one placement. Kept here beside the placement
## rules so the shape the player sees and the shape the tests reason about
## cannot drift apart.
static func build_volume(placement: Dictionary) -> FogVolume:
	var vol := FogVolume.new()
	vol.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	var extents: Vector3 = placement["extents"]
	vol.size = extents * 2.0
	vol.position = placement["pos"]
	var material := ShaderMaterial.new()
	material.shader = FIELD_SHADER
	material.set_shader_parameter("placed_density", placement["density"])
	material.set_shader_parameter("wind_dir", Wind.axis())
	material.set_shader_parameter("field_wavelength", FIELD_WAVELENGTH)
	material.set_shader_parameter("cross_wavelength", FIELD_CROSS_WAVELENGTH)
	material.set_shader_parameter("field_speed", FIELD_SPEED)
	material.set_shader_parameter("field_swing", FIELD_SWING)
	material.set_shader_parameter("ash_albedo", Volumetrics.ALBEDO)
	material.set_shader_parameter("field_time", 0.0)
	vol.material = material
	return vol


## Density at one world-space point in the travelling field before spatial fades.
##
## This is the CPU statement of the fog shader's arithmetic: it gives headless
## tests a real behavior to exercise while the renderer evaluates the same
## pattern per froxel. Every harmonic is a whole-number multiple of the primary
## downwind phase, so their temporal mean is exactly zero over one primary
## period. The pool's placed density therefore remains its resting mean.
static func field_density(placed_density: float, world_pos: Vector3, time: float) -> float:
	var along := Wind.axis()
	var across := Vector3(-along.z, 0.0, along.x).normalized()
	var advected := world_pos - along * FIELD_SPEED * time
	var wind_phase := advected.dot(along) / FIELD_WAVELENGTH
	var cross_phase := advected.dot(across) / FIELD_CROSS_WAVELENGTH
	var pattern := (
		0.45 * sin(wind_phase)
		+ 0.25 * sin(2.0 * wind_phase + cross_phase + 1.3)
		+ 0.18 * cos(3.0 * wind_phase - 2.0 * cross_phase + 0.4)
		+ 0.12 * cos(2.0 * wind_phase + world_pos.y / 1.4 + 0.7)
	)
	return placed_density * (1.0 + FIELD_SWING * pattern)


## Advances the field inside the volume. Its placement stays fixed.
static func apply_drift(volume: FogVolume, time: float) -> void:
	var material := volume.material as ShaderMaterial
	if material != null:
		material.set_shader_parameter("field_time", time)
