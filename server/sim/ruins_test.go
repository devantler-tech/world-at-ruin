package sim

import (
	"bytes"
	"os"
	"slices"
	"testing"
)

func testRuins(tb testing.TB, rings ...Footprint) *Ruins {
	tb.Helper()
	r, err := NewRuins(rings)
	if err != nil {
		tb.Fatal(err)
	}
	return r
}

func ruinBox(x0, z0, x1, z1 int64) Footprint {
	return Footprint{{x0, z0}, {x1, z0}, {x1, z1}, {x0, z1}}
}

func TestRuinValidation(t *testing.T) {
	for name, points := range map[string][]Footprint{
		"empty": nil, "count": make([]Footprint, maxRuinCount+1),
		"line": {{{0, 0}, {1, 1}}}, "corners": {make(Footprint, maxRuinCorners+1)},
		"outside":    {ruinBox(0, 0, 1, maxWorldExtentMM+1)},
		"span":       {ruinBox(0, 0, maxRuinSpanMM+1, 1)},
		"clockwise":  {{{0, 0}, {0, 1}, {1, 0}}},
		"duplicate":  {{{0, 0}, {1, 0}, {1, 1}, {1, 1}}},
		"not convex": {{{0, 0}, {3, 0}, {1, 1}, {0, 3}}},
		"star":       {{{1, 0}, {2, 3}, {0, 1}, {3, 1}, {0, 3}}},
	} {
		if _, err := NewRuins(points); err == nil {
			t.Errorf("accepted %s", name)
		}
	}
	// The greatest permitted edge and radius must still fit signed 64-bit math.
	points := Footprint{{0, 0}, {maxRuinSpanMM, maxRuinSpanMM}, {0, maxRuinSpanMM}}
	w := NewWorld(bigBounds)
	w.Ruins = testRuins(t, points)
	points[1] = [2]int64{} // mutating the source must not mutate the index
	if got := w.constrain(Vec3{X: 200_000}, Vec3{}, maxRadiusMM); got.X != 114_712 {
		t.Errorf("maximum radius: got %d", got.X)
	}
}

// An independent point-to-segment distance test checks every lattice point
// around skew and axis-aligned rings, including exactly tangent contacts.
// These tiny fixtures keep cross² safely in int64.
func overlapsRuin(points Footprint, x, z, r int64) bool {
	inside := true
	a := points[len(points)-1]
	for _, b := range points {
		dx, dz := b[0]-a[0], b[1]-a[1]
		u, v := x-a[0], z-a[1]
		cross, dot, length2 := dx*v-dz*u, u*dx+v*dz, dx*dx+dz*dz
		if cross < 0 {
			inside = false
		}
		if u*u+v*v < r*r || (dot > 0 && dot < length2 && cross*cross < length2*r*r) {
			return true
		}
		a = b
	}
	return inside
}

func TestRuinAxisMatchesDistance(t *testing.T) {
	for _, ring := range []Footprint{
		ruinBox(-7, -3, 1, 2),
		{{-9, 0}, {9, -1}, {4, 8}},
		{{-8, -4}, {2, -9}, {7, 0}, {-2, 7}},
	} {
		r := testRuins(t, ring)
		for radius := int64(1); radius <= 7; radius++ {
			for x := int64(-17); x <= 17; x++ {
				for z := int64(-17); z <= 17; z++ {
					want := overlapsRuin(ring, x, z, radius)
					_, x0, x1 := r.axis(0, x, x, z, radius)
					_, z0, z1 := r.axis(1, z, z, x, radius)
					if (x0 != x1) != want || (z0 != z1) != want {
						t.Fatalf("ring %v r=%d point (%d, %d): want overlap=%t, spans (%d,%d), (%d,%d)",
							ring, radius, x, z, want, x0, x1, z0, z1)
					}
				}
			}
		}
	}
}

func TestRuinStep(t *testing.T) {
	stone := testRuins(t, ruinBox(0, 0, 1000, 1000))
	gap := func(width int64) *Ruins {
		return testRuins(t, ruinBox(-1000, 0, 0, 1000), ruinBox(width, 0, 2000, 1000))
	}
	// Test the real step under both actor collision modes. All moves fit the
	// speed cap so the fixture expresses one tick of displacement directly.
	for _, tc := range []struct {
		name                       string
		r                          *Ruins
		x, z, dx, dz, wantX, wantZ int64
	}{
		{"off", nil, -400, 500, 140, 0, -260, 500},
		{"face", stone, -400, 500, 140, 0, -300, 500},
		{"slide", stone, -300, 500, 100, -100, -300, 400},
		{"free corner", stone, -500, -300, 700, 0, 200, -300},
		{"round corner", stone, -500, -180, 700, 0, -240, -180},
		{"round outward", stone, -500, -179, 700, 0, -241, -179},
		{"tight", gap(599), 300, -1000, 0, 3000, 300, -25},
		{"exact", gap(600), 300, -1000, 0, 3000, 300, 2000},
		{"spawn tie", stone, 500, 500, 0, 100, -300, 500},
		{"one mm inside", stone, 400, 1299, 0, -20, 400, 1300},
		{"long reverse", stone, 500, 500_000, 0, -900_000, 500, 1300},
	} {
		t.Run(tc.name, func(t *testing.T) {
			for _, swept := range []bool{false, true} {
				w := NewWorld(bigBounds)
				w.Ruins, w.SweptCollision = tc.r, swept
				e := w.Add(Entity{ID: 1, Radius: 300, MaxSpeed: maxIntentComponentMM,
					Pos: Vec3{X: tc.x, Y: 123, Z: tc.z}, Intent: Vec3{X: tc.dx * TickHz, Z: tc.dz * TickHz}})
				w.Step()
				if e.Pos != (Vec3{X: tc.wantX, Y: 123, Z: tc.wantZ}) {
					t.Fatalf("swept=%t: got %+v, want (%d,123,%d)", swept, e.Pos, tc.wantX, tc.wantZ)
				}
			}
		})
	}
}

func TestRuinSpawnInOverlappingStones(t *testing.T) {
	// Negative X exits the first obstacle into a second. Only +X is clear
	// within the zone. Reversing file order must yield the same free point.
	a, b := ruinBox(-5000, -1000, -4000, 1000), ruinBox(-6000, -1000, -5200, 1000)
	for _, rings := range [][]Footprint{{a, b}, {b, a}} {
		w := NewWorld(Bounds{Min: Vec3{X: -6000}, Max: Vec3{}})
		w.Ruins = testRuins(t, rings...)
		e := w.Add(Entity{ID: 1, Pos: Vec3{X: -4750}, Radius: 300})
		w.Step()
		if e.Pos.X != -3700 {
			t.Fatalf("got %+v", e.Pos)
		}
	}
}

func TestRuinSeparationBlockedPush(t *testing.T) {
	for _, pair := range [][2]EntityID{{1, 2}, {2, 1}} {
		w := NewWorld(bigBounds)
		w.Ruins = testRuins(t, ruinBox(0, -1000, 1, 1000))
		pinned := w.Add(Entity{ID: pair[0], Pos: Vec3{X: -300}, Radius: 300})
		other := w.Add(Entity{ID: pair[1], Pos: Vec3{X: -650}, Radius: 300})
		w.Step()
		if pinned.Pos.X != -300 || other.Pos.X != -900 {
			t.Fatalf("pushed through stone or lost transfer: %+v %+v", pinned.Pos, other.Pos)
		}
	}
}

// TestZoneContainerRuinPillar ties the image smoke's deterministic result to
// actor 3's first eastward leg across a shrine pillar's capsule boundary.
func TestZoneContainerRuinPillar(t *testing.T) {
	layout, err := os.ReadFile("../../client/registries/ruin_footprints.json")
	if err != nil {
		t.Fatal(err)
	}
	points, err := ReadFootprints(bytes.NewReader(layout))
	if err != nil {
		t.Fatal(err)
	}
	open, blocked := NewDemoWorld(), NewDemoWorld()
	blocked.Ruins = testRuins(t, points...)
	for tick := 1; tick <= 90; tick++ {
		for _, world := range []*World{open, blocked} {
			DriveDemoTick(world)
			world.Step()
		}
		if tick == 45 && open.Get(3).Pos != blocked.Get(3).Pos {
			t.Fatal("demo actor must start the eastward leg at the same position in both worlds")
		}
	}
	if pos, hash := open.Get(3).Pos, open.Hash(); pos != (Vec3{X: 3735, Z: 4265}) || hash != 0xc98a609cc047d5fe {
		t.Fatalf("without footprints the demo must move past the contact point: position %v, hash %016x", pos, hash)
	}
	if pos, hash := blocked.Get(3).Pos, blocked.Hash(); pos != (Vec3{X: 3272, Z: 4265}) || hash != 0x348a253ca86d97e6 {
		t.Fatalf("with footprints the demo must stop at the pillar: position %v, hash %016x", pos, hash)
	}
}

// BenchmarkRuinTick measures a complete World.Step at the upper end of
// BenchmarkSeparation (4096 actors), including the same position restore
// each tick to repeat the contact workload instead of drifting out of town.
// A third run multiplies the layout by ten with all extra stone far away.
//
// GOMAXPROCS=1 go test -run '^$' -bench '^BenchmarkRuinTick$' -benchmem ./sim
func BenchmarkRuinTick(b *testing.B) {
	data, err := os.ReadFile("../../client/registries/ruin_footprints.json")
	if err != nil {
		b.Fatal(err)
	}
	rings, err := ReadFootprints(bytes.NewReader(data))
	if err != nil {
		b.Fatal(err)
	}
	live := testRuins(b, rings...)
	more := slices.Clone(rings)
	for dx := int64(250_000); dx <= 750_000; dx += 250_000 {
		for dz := int64(-250_000); dz <= 250_000; dz += 250_000 {
			for _, ring := range rings {
				shifted := slices.Clone(ring)
				for i := range shifted {
					shifted[i][0] += dx
					shifted[i][1] += dz
				}
				more = append(more, shifted)
			}
		}
	}

	seed := packedGrid(64, 3100, 300)
	// Approach the west tip of every obstacle with a capsule 50 mm
	// short of contact. The remaining actors move through the same zone.
	for i, ring := range rings {
		tip := ring[0]
		for _, p := range ring {
			if p[0] < tip[0] {
				tip = p
			}
		}
		seed[i].Pos = Vec3{X: tip[0] - 350, Z: tip[1]}
	}
	// Separate the spawn grid once before timing so a blocked approach
	// does not also pay for ejection from inside stone every tick.
	settled := buildFrom(bigBounds, seed)
	settled.Ruins = live
	settled.Step()
	for i := range seed {
		seed[i].Pos = settled.Get(seed[i].ID).Pos
		seed[i].Intent.X, seed[i].MaxSpeed = 4000, 4000
	}

	for _, tc := range []struct {
		name string
		r    *Ruins
	}{
		{"off", nil},
		{"layout", live},
		{"layout+9_remote", testRuins(b, more...)},
	} {
		b.Run(tc.name, func(b *testing.B) {
			w := NewWorld(bigBounds)
			w.Ruins = tc.r
			actors := make([]*Entity, len(seed))
			for i, e := range seed {
				actors[i] = w.Add(e)
			}
			b.ReportAllocs()
			for b.Loop() {
				for i, e := range actors {
					e.Pos = seed[i].Pos
				}
				w.Step()
			}
		})
	}
}

func TestRuinShortenedSweep(t *testing.T) {
	// The mover's full X and Z sweeps clear this stone. A second capsule
	// stops the move early on the diagonal, inside the stone unless clamped.
	w := NewWorld(bigBounds)
	w.Ruins, w.SweptCollision = testRuins(t, ruinBox(-100, -100, 100, 100)), true
	mover := w.Add(Entity{ID: 1, Radius: 300, Pos: Vec3{X: -1000, Z: -1000},
		Intent: Vec3{X: 60_000, Z: 60_000}, MaxSpeed: 100_000})
	w.Add(Entity{ID: 2, Radius: 300, Pos: Vec3{X: 400, Z: 400}})
	w.Step()
	if mover.Pos.Z != -400 {
		t.Fatalf("shortened move missed the near face: %+v", mover.Pos)
	}
}
