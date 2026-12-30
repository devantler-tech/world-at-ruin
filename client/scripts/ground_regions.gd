class_name GroundRegions
extends RefCounted

## The Reach's ground regions: what the ground is MADE OF, decided per place.
##
## Before this, the whole 220 m world drew from one three-colour palette, so
## walking 200 m changed nothing about the ground. The fix the art direction
## asks for (docs/art-direction/README.md) is not more noise — it is for the
## generator to make DECISIONS. So the world is partitioned into a handful of
## named regions, each with its own palette, and a place belongs to exactly
## one of them.
##
## Two properties are deliberate:
##
##   1. DECIDED INTERIORS. Away from a boundary a place is its region's palette
##      outright, not a blend of everything nearby. A continuous blend of four
##      palettes is just the old uniform field with extra steps.
##   2. TRANSITIONS, NOT SEAMS. Within `BLEND_BAND` metres of a boundary the
##      competing palettes mix, so the change reads as ground giving way to
##      other ground rather than a cut in the terrain. This holds EVERYWHERE,
##      including where three regions meet — see `region_for` for why that took
##      weighting every region rather than only the runner-up.
##
## A region is a SUBSTANCE, not a tint: each carries its own roughness as well
## as its own colours, so scoured stone answers the low sun differently from
## loose ash. Colour alone would have made them one material in four paints.
##
## It also carries its own LANDFORM (`amp`, `ridged`), because colour alone
## could not carry the regions far enough. The measurements below found the
## ceiling honestly: this world's haze and low sun eat roughly two thirds of
## any ground-colour difference, and looking ACROSS a boundary moved a frame by
## 0.013 luma. Shape has no such ceiling — a silhouette is still a silhouette
## twenty metres out — so the landform axis is what makes a region read as a
## place rather than as paint underfoot. See `landform_for`.
##
## Everything here is integer-hash derived from the world seed: no `randf()`,
## no `FastNoiseLite`, no static mutable state. The same seed gives the same
## regions on every boot and every platform, which `ground_regions_test.gd`
## pins with its own golden — the world determinism golden cannot do it,
## because that fingerprint hashes geometry and never looks at vertex colour.

## Sites are placed one per cell of a GRID x GRID jittered grid. A jittered
## grid rather than free scatter because free scatter clumps, and a clump
## leaves part of the world with no region of its own — the very defect this
## is fixing.
const GRID := 3
const SITE_COUNT := GRID * GRID

## How far from a region boundary the two palettes are still mixing, in metres.
## Wide enough to read as ground changing underfoot at walking pace, narrow
## against the ~73 m cells so interiors stay decided.
const BLEND_BAND := 9.0

## How far a site may wander from its cell centre, as a fraction of the cell.
## Below 0.5 so cells cannot swap places and the grid's spread guarantee holds.
const JITTER := 0.34

## The palettes. Each region names a substance and states it in three colours,
## matching the layers `_ground_color` already blends: ash on the flats, rock
## where height exposes it, scorch in the sheltered lows.
##
## They stay inside the world's register — this is a burned world, so nothing
## here is saturated or fresh — but the SEPARATION between them is much wider
## than it looks on paper, and that is measured rather than taste.
##
## The Reach is lit by a low orange sun through heavy haze, and both multiply
## every surface toward the same warm value. A first pass at this used gentle,
## tasteful differences (ash values spanning 0.26-0.44 luma) and rendered as
## ONE uniform ochre wash: the regions were reaching the screen correctly and
## were still invisible. A control that swapped the palettes for saturated
## primaries proved the path was sound and the differences merely too small.
##
## Two consequences that will outlive these particular numbers:
##
##   * SEPARATE BY VALUE FIRST. Hue is what this atmosphere eats. `rustmoor`
##     is the hardest region to read precisely because ochre sits closest to
##     the sun's own colour, so it is pitched darker than `ashflats` rather
##     than merely more orange.
##   * THIS READS UNDERFOOT, NOT ACROSS THE WORLD — and the atmosphere eats
##     most of it. Measured against the same cameras on the pre-region build:
##     standing ON the bonepale moved the frame by 0.034 luma (a 16% relative
##     change), while looking ACROSS a boundary twenty metres out moved it by
##     0.013, and the original distance vantages by 0.010 with under half a
##     degree of hue. The baked vertex colours span a 3.1x luma range
##     (cinderreach 0.140 to bonepale 0.437), so roughly a THIRD of the
##     difference reaches the screen; the low sun, the haze and the exposure
##     take the rest.
##
##     That ceiling is not something a palette can fix — pushing the colours
##     far enough to beat it would leave the world's register entirely. It is
##     tracked separately, and it bounds what any ground-colour work here can
##     deliver until it moves.
const REGIONS: Array[Dictionary] = [
	{
		# The baseline Ashfall ground. Unchanged from the pre-region palette,
		# so the shrine and the frames already captured there still read as
		# themselves.
		&"name": &"ashflats",
		&"ash": Color(0.38, 0.345, 0.31),
		&"rock": Color(0.24, 0.22, 0.21),
		&"scorch": Color(0.16, 0.14, 0.13),
		# Loose ash: the baseline surface, and the roughest ground here.
		&"rough": 0.0,
		# The reference landform, and the one that must not move: `amp` 1 with
		# no ridging reproduces the pre-landform height field EXACTLY, which is
		# what keeps the shrine — pinned to this region — and every frame
		# already captured there reading as itself.
		&"amp": 1.0,
		&"ridged": 0.0,
		# The baseline cover profile. Keeping every multiplier neutral makes
		# the region preview byte-for-byte equivalent where ashflats owns the
		# ground, and gives the other regions an honest reference.
		&"foliage_density": 1.0,
		&"foliage_kinds": [1.0, 1.0, 1.0, 1.0],
		# Loose ash buries most stone, including moderately sloped faces.
		&"stone_density": 0.35,
		&"stone_scour": 0.58,
	},
	{
		# Where the burn sat longest: much darker, and warm rather than neutral.
		&"name": &"cinderreach",
		&"ash": Color(0.24, 0.155, 0.125),
		&"rock": Color(0.15, 0.10, 0.08),
		&"scorch": Color(0.10, 0.065, 0.05),
		# Fire-fused crust: slightly slicker than loose ash.
		&"rough": -0.06,
		# The Reach's high ground: the tallest, most open relief in the world,
		# and the one region that stands ABOVE the ashflats rather than below
		# it. The burn pooled here longest because this is where it could
		# climb — long uncreased swells rather than dunes or spines, so the
		# height reads as landscape the eye can cross rather than as clutter.
		#
		# Its ground carries this: measured on the shipped seed, the steepest
		# collision face inside cinderreach is 43.38 degrees at this amplitude,
		# under the 45 degree floor limit, and the world's own steepest face is
		# unchanged at 44.18 — this region got taller without the world getting
		# steeper anywhere. See `LANDFORM_GRADIENT_BUDGET` for why the
		# arithmetic budget could not see that and the measurement can.
		&"amp": 1.15,
		&"ridged": 0.0,
		# Burnt high ground is sparse and rubble-led: little living cover
		# survived, while exposed debris remains legible at a distance.
		&"foliage_density": 0.55,
		&"foliage_kinds": [0.35, 0.45, 0.85, 1.45],
		# The burnt high ground retains more bare, fire-fused stone.
		&"stone_density": 0.50,
		&"stone_scour": 0.72,
	},
	{
		# Ash scoured off down to the pale stone beneath: much lighter, and the
		# only cool ground in the Reach.
		&"name": &"bonepale",
		&"ash": Color(0.55, 0.545, 0.525),
		&"rock": Color(0.35, 0.345, 0.33),
		&"scorch": Color(0.23, 0.23, 0.22),
		# Scoured stone, wind-polished: the least rough ground in the Reach.
		&"rough": -0.14,
		# The same wind that stripped the ash off exposed what it was lying on:
		# low ground with rock spines standing out of it, rather than dunes.
		# The only region that creases, and — because creasing spends most of
		# the gradient budget (see LANDFORM_GRADIENT_BUDGET) — the shortest.
		# That is the right way round for scoured ground anyway: what the wind
		# took away is gone, and the spines are what it could not move.
		&"amp": 0.55,
		&"ridged": 0.85,
		# Wind-scoured stone carries bone and rubble decisions instead of
		# generic grass, with enough bare ground for the pale rock to read.
		&"foliage_density": 0.70,
		&"foliage_kinds": [0.45, 0.30, 1.65, 1.25],
		# Wind strips the pale ground, exposing broad stone patches.
		&"stone_density": 0.72,
		&"stone_scour": 0.80,
	},
	{
		# Ground stained by the inherited machines rusting into it — ochre, the
		# one colour the world did not make itself. Ochre sits close to this
		# world's sun, so hue alone cannot carry it (measured — see the note on
		# separation below): it is pitched DARKER than the ashflats so value
		# does the separating.
		&"name": &"rustmoor",
		&"ash": Color(0.42, 0.275, 0.135),
		&"rock": Color(0.27, 0.175, 0.085),
		&"scorch": Color(0.18, 0.115, 0.055),
		# Corroded, pitted ground: rougher even than the ash.
		&"rough": 0.05,
		# A moor: low, broad and broken. Under the ashflats in height, with just
		# enough creasing to sink its hollows without raising spines, so it
		# reads as worked-over ground rather than as either dunes or stone.
		# Kept well below the 1/3 inversion point (see `shape`) — at 0.30 its
		# rises were within a whisker of flattening into plateaus.
		&"amp": 0.80,
		&"ridged": 0.20,
		# The low moor shelters the densest scrub; grass thins while corroded
		# rubble still punctuates the hollows.
		&"foliage_density": 1.25,
		&"foliage_kinds": [1.25, 0.75, 0.55, 1.15],
		# Sheltered hollows retain cover even where their crust is broken.
		&"stone_density": 0.42,
		&"stone_scour": 0.61,
	},
]

## 🔴 THE GRADIENT BUDGET — what a region's landform may cost in steepness.
##
## The Reach's ground runs close to its walkability ceiling. Measured on the
## shipped seed away from the massif (whose buried skirt is deliberately a
## cliff), the steepest collision face in the open world is **44.18 degrees**
## against a character floor limit of 45 — 0.82 degrees of real margin. A
## landform that overspends does not read as dramatic; it produces ground the
## wanderer can see and cannot enter.
##
## Both knobs spend the same budget, and the crease spends more than it looks:
##
##   * `amp` scales the field's gradient directly.
##   * `ridged` scales it by up to **2x**, because `-2|n|` is twice as steep as
##     `n`. A crease is a doubling of slope, not a decoration on top of one.
##
## So a landform costs `amp * lerp(1, 2, ridged)`. A first pass ignored that and
## gave the scoured region `amp` 1.35 with `ridged` 0.8 — a cost of 2.43 — which
## took the open ground to **58 degrees** and made a whole region unwalkable
## while every other guard stayed green. Catching THAT is what this number is
## for, and all it is for.
##
## 🔴 It is a COARSE cap, not the walkability law. The cost model prices every
## region as if it sat on the world's steepest ground, and no region does. Real
## steepness is a property of the base field under a region's own cells, and
## those differ enormously: measured per region on the shipped seed, the
## steepest face runs from **36.92** degrees under `bonepale` to **41.55** under
## `ashflats`. A single global ceiling has to be set for the worst of them, so
## it silently underprices every other region's headroom.
##
## The model is wrong by degrees, not decimals, and predictably so. Scaling a
## region's whole grade by its cost ratio says `cinderreach` reaches **46.5**
## degrees at `amp` 1.15 — past the floor limit, so forbidden. It reaches
## **43.38**, and is walkable. The over-prediction is structural rather than a
## bad constant: a region's steepest face is carried in large part by the global
## detail layer and by its boundaries, and NEITHER of those scales with `amp`,
## so no arithmetic on the landform term alone can price it. Trusting the model
## over the measurement is how a walkable landform gets forbidden.
##
## So the real law is MEASURED, per region, by `region_landform_test` arm 5,
## which ratchets each region against its own ground. This cap sits well above
## every shipped cost and exists only to stop an absurd landform before the
## sweep has to.
##
## 🔴 A region's steepness is not wholly its own property. An amplitude STEP
## between neighbours is itself a gradient, and it falls at their boundary
## rather than inside either region — which is where the Reach's steepest open
## ground actually is: the worst face inside any decided region is 43.38, while
## the world's worst is 44.18. So a region's own numbers can never account for
## the whole world, and narrowing the amplitude step between neighbours is a way
## to spend less gradient at their boundary rather than more.
const LANDFORM_GRADIENT_BUDGET := 1.30


## What a region's landform costs against `LANDFORM_GRADIENT_BUDGET`.
static func landform_cost(amp: float, ridged: float) -> float:
	return amp * lerpf(1.0, 2.0, ridged)


## The cell holding the world origin, which is where the shrine stands. Pinned
## to `ashflats` so the starting ground is the established one and a re-seed
## can never reskin the opening shot.
const ORIGIN_CELL := (GRID * GRID) / 2


## A region site: its position in world metres and which region it declares.
class Site:
	extends RefCounted
	var x: float
	var z: float
	var region: int

	func _init(px: float, pz: float, r: int) -> void:
		x = px
		z = pz
		region = r


## 32-bit integer avalanche (Murmur-style finaliser). Used instead of any
## engine RNG so region layout is reproducible across boots and platforms by
## construction rather than by hoping a generator is stable.
static func _hash_u32(value: int) -> int:
	var x := value & 0xFFFFFFFF
	x = ((x ^ (x >> 16)) * 0x7feb352d) & 0xFFFFFFFF
	x = ((x ^ (x >> 15)) * 0x846ca68b) & 0xFFFFFFFF
	x = (x ^ (x >> 16)) & 0xFFFFFFFF
	return x


## `_hash_u32` mapped to [0, 1) — the one platform-independent "unit hash" every
## deterministic per-cell attribute in the client derives from (region layout
## here, slab lip thickness in `ExposedSlabGeometry`), so no second integer mixer
## with its own constants ever needs auditing.
static func unit_hash(value: int) -> float:
	return float(_hash_u32(value)) / 4294967296.0


## Which region each site declares.
##
## Built from a fixed multiset that cycles through every region, then shuffled,
## so EVERY region is guaranteed to appear somewhere in the world. Drawing each
## site's region independently would let a seed produce a world missing one
## entirely — variety left to chance is what this is replacing.
static func _region_assignment(world_seed: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in SITE_COUNT:
		out.append(i % REGIONS.size())
	# Fisher-Yates, hashed. Descending so each draw is over a shrinking range.
	for i in range(SITE_COUNT - 1, 0, -1):
		var j := int(unit_hash(world_seed * 7919 + i * 104729 + 17) * float(i + 1))
		j = clampi(j, 0, i)
		var tmp := out[i]
		out[i] = out[j]
		out[j] = tmp
	# The shrine's ground is not up for grabs: whatever landed on the origin
	# cell trades places with the ashflats site, preserving the multiset (and
	# so the guarantee that every region still appears).
	if out[ORIGIN_CELL] != 0:
		for i in SITE_COUNT:
			if out[i] == 0:
				out[i] = out[ORIGIN_CELL]
				out[ORIGIN_CELL] = 0
				break
	return out


## The region sites for a seed, over a world `extent` metres on a side and
## centred on the origin. Ordered by cell index, so site N is always cell N.
static func sites(world_seed: int, extent: float) -> Array[Site]:
	var out: Array[Site] = []
	var regions := _region_assignment(world_seed)
	var cell := extent / float(GRID)
	for iz in GRID:
		for ix in GRID:
			var index := iz * GRID + ix
			# Cell centre, then jittered inside the cell.
			var cx := (float(ix) + 0.5) * cell - extent * 0.5
			var cz := (float(iz) + 0.5) * cell - extent * 0.5
			var jx := (unit_hash(world_seed * 2654435761 + index * 2 + 1) - 0.5) * 2.0 * JITTER * cell
			var jz := (unit_hash(world_seed * 2654435761 + index * 2 + 2) - 0.5) * 2.0 * JITTER * cell
			out.append(Site.new(cx + jx, cz + jz, regions[index]))
	return out


## How strongly each region competes for a place.
##
## Returns `{ region, neighbour, blend, shares }`:
##   * `region`    — the region owning the place (the nearest site's).
##   * `neighbour` — the strongest region that is NOT the owner, or the owner
##     itself where nothing else competes. For tests and evidence.
##   * `blend`     — the owner's share, in (0, 1]. **1.0 means fully decided**;
##     0.5 is an even two-way meeting; lower where three regions meet.
##   * `shares`    — the normalised weight of every region, indexed like REGIONS.
##
## 🔴 EVERY competing region is weighted, not just the runner-up, and that is a
## correctness requirement rather than a refinement. Cross-fading the owner only
## against its SECOND-nearest site puts a hard seam wherever the *second* site's
## identity changes while the owner stays put: the mix jumps from one palette to
## another in a single step. Not hypothetical — on the shipped seed that
## produced a **0.185 one-step colour jump at (49.6, 34.0)**, larger than the gap
## between some whole regions, and it survived every site-to-site walk a test
## could take because the discontinuity lies where the THIRD site takes over.
## `ground_regions_test._test_palette_is_continuous` now RED-proves it.
##
## Weighting every region removes it by construction: a region's weight falls
## continuously to zero as it stops competing, so no region can appear or vanish
## in a step. Taking the MAX weight per region (not the sum) is what makes two
## sites of the same region meeting a non-event — the owner keeps weight 1 and
## the place stays decided, with no special case needed.
##
## `region_sites` is passed in rather than rebuilt per call: the terrain grid
## asks about ~16k places, and rebuilding nine sites for each of them would
## allocate its way through the whole bake for no reason. The seed/extent
## wrappers below are the convenience form for tests and one-off queries.
static func region_for(region_sites: Array[Site], x: float, z: float) -> Dictionary:
	var dists := PackedFloat32Array()
	var nearest := -1
	var nearest_d := INF
	for i in region_sites.size():
		var s := region_sites[i]
		var dx := x - s.x
		var dz := z - s.z
		var d := sqrt(dx * dx + dz * dz)
		dists.append(d)
		if d < nearest_d:
			nearest_d = d
			nearest = i

	# Per-region weight: 1 for the nearest site, falling linearly to 0 for a
	# site a full BLEND_BAND further away. Continuous in position, so the mix is.
	var weights := PackedFloat32Array()
	for _r in REGIONS.size():
		weights.append(0.0)
	for i in region_sites.size():
		var w := 1.0 - (dists[i] - nearest_d) / BLEND_BAND
		if w <= 0.0:
			continue
		var r: int = region_sites[i].region
		if w > weights[r]:
			weights[r] = w

	var total := 0.0
	for r in REGIONS.size():
		total += weights[r]

	var owner: int = region_sites[nearest].region
	var shares := PackedFloat32Array()
	var other := owner
	var other_w := 0.0
	for r in REGIONS.size():
		shares.append(weights[r] / total)
		if r != owner and weights[r] > other_w:
			other_w = weights[r]
			other = r
	return {
		&"region": owner,
		&"neighbour": other,
		&"blend": shares[owner],
		&"shares": shares,
	}


## The ground palette at a place: `{ ash, rock, scorch, rough }`, already
## cross-faded across every region competing for it. The whole interface the
## world generator needs.
static func palette_for(region_sites: Array[Site], x: float, z: float) -> Dictionary:
	var at := region_for(region_sites, x, z)
	var shares: PackedFloat32Array = at[&"shares"]
	var owner: int = at[&"region"]
	if at[&"blend"] >= 1.0:
		var only: Dictionary = REGIONS[owner]
		return {
			&"ash": only[&"ash"],
			&"rock": only[&"rock"],
			&"scorch": only[&"scorch"],
			&"rough": only[&"rough"],
		}
	var ash := Color(0.0, 0.0, 0.0)
	var rock := Color(0.0, 0.0, 0.0)
	var scorch := Color(0.0, 0.0, 0.0)
	var rough := 0.0
	for r in REGIONS.size():
		var w := shares[r]
		if w <= 0.0:
			continue
		var reg: Dictionary = REGIONS[r]
		var a: Color = reg[&"ash"]
		var k: Color = reg[&"rock"]
		var s: Color = reg[&"scorch"]
		ash += a * w
		rock += k * w
		scorch += s * w
		rough += float(reg[&"rough"]) * w
	return {&"ash": ash, &"rock": rock, &"scorch": scorch, &"rough": rough}


## The cover profile at a place: `{ density, kinds }`, cross-faded through the
## same continuous region shares as palette and landform. Blending the knobs
## before scatter keeps the fixed prop budget and removes a density or kind
## step at every boundary, including a three-region meeting.
static func foliage_for(region_sites: Array[Site], x: float, z: float) -> Dictionary:
	var at := region_for(region_sites, x, z)
	var owner: int = at[&"region"]
	if at[&"blend"] >= 1.0:
		var only: Dictionary = REGIONS[owner]
		return {
			&"density": _scalar_profile(at, &"foliage_density"),
			&"kinds": (only[&"foliage_kinds"] as Array).duplicate(),
		}
	var shares: PackedFloat32Array = at[&"shares"]
	var kinds := [0.0, 0.0, 0.0, 0.0]
	for r in REGIONS.size():
		var w := shares[r]
		if w <= 0.0:
			continue
		var region: Dictionary = REGIONS[r]
		var region_kinds: Array = region[&"foliage_kinds"]
		for kind in kinds.size():
			kinds[kind] += float(region_kinds[kind]) * w
	return {&"density": _scalar_profile(at, &"foliage_density"), &"kinds": kinds}


## Exposure and slope thresholds, blended before the shared slab field is sampled.
## Density controls the ash-sheet noise threshold, not a promised area percentage.
## Scour controls how steep a face must be before ash stops covering it.
static func stone_for(region_sites: Array[Site], x: float, z: float) -> Vector2:
	var interior := _stone_interior(region_sites, x, z)
	if interior >= 0:
		return _stone_profile(REGIONS[interior])
	var at := region_for(region_sites, x, z)
	return Vector2(1.0 - _scalar_profile(at, &"stone_density"),
		1.0 - _scalar_profile(at, &"stone_scour"))


## Most slab probes have only one site in range. Avoid allocating the
## blend arrays there. Near the band edge allow 1 mm for region_for's
## binary32 distances across this 220 m world. All ties and possible
## blends still use every competing region.
static func _stone_interior(region_sites: Array[Site], x: float, z: float) -> int:
	var nearest := INF
	var second := INF
	var owner := -1
	for site in region_sites:
		var dx := x - site.x
		var dz := z - site.z
		var squared := dx * dx + dz * dz
		if squared < nearest:
			second = nearest
			nearest = squared
			owner = site.region
		elif squared < second:
			second = squared
	return owner if sqrt(second) - sqrt(nearest) > BLEND_BAND + 0.001 else -1


static func _stone_profile(region: Dictionary) -> Vector2:
	return Vector2(1.0 - float(region[&"stone_density"]), 1.0 - float(region[&"stone_scour"]))


## Terrain and cave contact must agree before the first frame. An ordinary
## launch gets raised stone. An explicit override still accepts only "1" as on.
static func plates_at_boot() -> bool:
	return not OS.has_environment("WAR_GROUND_PLATES") or OS.get_environment("WAR_GROUND_PLATES") == "1"


## Both ground shaders consume the same data and all-region weighting.
static func configure_stone(material: ShaderMaterial, region_sites: Array[Site],
		enabled: bool) -> void:
	var positions := PackedVector3Array()
	for site in region_sites:
		positions.append(Vector3(site.x, site.z, site.region))
	var profiles := PackedVector2Array()
	for region: Dictionary in REGIONS:
		profiles.append(_stone_profile(region))
	material.set_shader_parameter("stone_region_sites", positions)
	material.set_shader_parameter("stone_region_profiles", profiles)
	material.set_shader_parameter("stone_region_blend_band", BLEND_BAND)
	material.set_shader_parameter("region_stone_enabled", enabled)


## The landform at a place: `{ amp, ridged }`, cross-faded across every region
## competing for it exactly as `palette_for` cross-fades the colours.
##
## 🔴 The PARAMETERS are blended, not the finished heights. Both are continuous,
## so either would remove seams; the difference is what a boundary looks like.
## Blending finished heights averages a creased landform with an uncreased one,
## which leaves a softened crease standing in the band — a ghost ridge in
## ground that belongs to neither region. Blending the parameters applies the
## crease operator ONCE, at a strength that falls to zero, so the ridging reads
## as fading out. That is the transition the ground is meant to describe.
##
## Continuity comes free and by construction: `shares` is continuous in
## position (see `region_for`), `amp` and `ridged` are linear in `shares`, and
## `shape` is continuous in both. No band-specific special case exists, and
## none is needed — including where three regions meet.
static func landform_for(region_sites: Array[Site], x: float, z: float) -> Dictionary:
	var at := region_for(region_sites, x, z)
	return {&"amp": _scalar_profile(at, &"amp"), &"ridged": _scalar_profile(at, &"ridged")}


## Preserve the decided-interior fast path and the ordered region shares.
static func _scalar_profile(at: Dictionary, key: StringName) -> float:
	if at[&"blend"] >= 1.0:
		return float((REGIONS[int(at[&"region"])] as Dictionary)[key])
	var shares: PackedFloat32Array = at[&"shares"]
	var value := 0.0
	for r in REGIONS.size():
		var w := shares[r]
		if w <= 0.0:
			continue
		value += float((REGIONS[r] as Dictionary)[key]) * w
	return value


## How much the ridge operator is lifted so it does not raise the ground it is
## applied to.
##
## `-2|n|` creases a noise field into spines, but it is also strictly negative,
## so applying it would sink a ridged region several metres relative to its
## neighbours — a landform change smuggling a bulk height change in with it.
## The lift cancels that: it is `mean(2|n|)` measured over the shipped world's
## own base field on a 129x129 grid, which is what makes `ridge` mean-zero
## THERE rather than for some idealised noise distribution.
##
## Measured, not assumed. It follows the field: change the base noise's
## frequency, octaves or type and this must be re-measured, which
## `region_landform_test._test_ridge_is_mean_zero` fails loudly if you forget.
const RIDGE_LIFT := 0.5623


## The ridge operator: creases a smooth field into spines.
##
## A smooth field's zero crossings become its peaks, so the rounded tops of the
## base noise turn into sharp lines — the difference between a dune and an
## exposed rock spine. This is the "make the generator produce DECISIONS"
## instruction from `docs/art-direction/README.md` applied to landform: an edge
## a shader cannot fake and more octaves cannot produce.
static func ridge(n: float) -> float:
	return RIDGE_LIFT - 2.0 * absf(n)


## A region's landform applied to a sample of the world's base noise field.
## Returns noise units — the caller scales by its own height amplitude.
##
## ⚠️ `ridged` IS NOT A DIAL FROM "ROLLING" TO "MORE ROLLING". Expanding it for
## a rise (`n > 0`) gives `n * (1 - 3 * ridged) + ridged * RIDGE_LIFT`, so the
## rises flatten as `ridged` climbs, stand FLAT at exactly **1/3**, and INVERT
## above it — past a third, what was a hill becomes a hollow and the field's
## zero crossings become its ridge lines. That inversion is the whole point at
## `bonepale`'s 0.85; it is a trap anywhere else. Hollows meanwhile only ever
## deepen (`n * (1 + ridged)`), which is why a small `ridged` reads as ground
## that sags rather than ground that peaks.
##
## Measured consequence, isolated from `amp` and from the world's detail layer:
## the second-difference ratio against the same region unridged is exactly
## 1.0000 at `ridged` 0, **2.11** at 0.85, and DIPS BELOW 1 either side of the
## inversion point, where the flattening rises cancel the deepening hollows.
## `region_landform_test._test_ridging_creases_the_field` pins both ends.
static func shape(base_noise: float, amp: float, ridged: float) -> float:
	return lerpf(base_noise, ridge(base_noise), ridged) * amp


## Convenience wrappers: build the sites, then ask. For tests, evidence and
## any caller with a single question — never for a bake loop.
static func region_at(world_seed: int, extent: float, x: float, z: float) -> Dictionary:
	return region_for(sites(world_seed, extent), x, z)


static func palette_at(world_seed: int, extent: float, x: float, z: float) -> Dictionary:
	return palette_for(sites(world_seed, extent), x, z)


## The name of the region owning a place. For logs, tests and evidence.
static func region_name(world_seed: int, extent: float, x: float, z: float) -> StringName:
	return REGIONS[region_at(world_seed, extent, x, z)[&"region"]][&"name"]
