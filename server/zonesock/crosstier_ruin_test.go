package zonesock

import (
	"bytes"
	"encoding/json"
	"os"
	"testing"

	"github.com/devantler-tech/world-at-ruin/server/internal/groundgoldens"
	"github.com/devantler-tech/world-at-ruin/server/sim"
	"github.com/devantler-tech/world-at-ruin/server/wire"
)

// TestCrossTierRuinPositions replays the client's fixed input traces via the
// socket's real speed conversion and the authoritative one-actor step.
func TestCrossTierRuinPositions(t *testing.T) {
	raw, err := os.ReadFile("../../client/tests/data/ruin_step_goldens.json")
	if err != nil {
		t.Fatal(err)
	}
	var f groundgoldens.RuinFixture
	if err := json.Unmarshal(raw, &f); err != nil {
		t.Fatal(err)
	}
	if f.Version != 1 || len(f.Cases) != 7 || f.Spec.CollisionMode != "ruins_v1" {
		t.Fatal("incomplete ruin corpus")
	}
	layout, err := os.ReadFile("../../client/registries/ruin_footprints.json")
	if err != nil {
		t.Fatal(err)
	}
	points, err := sim.ReadFootprints(bytes.NewReader(layout))
	if err != nil {
		t.Fatal(err)
	}
	index, err := sim.NewRuins(points)
	if err != nil {
		t.Fatal(err)
	}
	cfg := f.Spec
	replay := func(row groundgoldens.RuinCase, ruins *sim.Ruins) (int, groundgoldens.Vector) {
		w := sim.NewWorld(sim.Bounds{Min: sim.Vec3{X: cfg.MinX, Y: cfg.MinY, Z: cfg.MinZ}, Max: sim.Vec3{X: cfg.MaxX, Y: cfg.MaxY, Z: cfg.MaxZ}})
		w.Ruins = ruins
		e := w.Add(sim.Entity{ID: 1, Pos: sim.Vec3(row.Initial), Radius: f.Radius, MaxSpeed: cfg.MaxSpeedMMPerS})
		for i, expected := range row.Positions {
			intent := wire.MovementIntent{Sequence: uint64(i + 1), X: row.Sample.X, Z: row.Sample.Z, Sprint: row.Sample.Sprint}
			if _, err := wire.EncodeIntent(intent); err != nil {
				t.Fatal(err)
			}
			w.SetIntent(e.ID, movementVelocity(intent, e.MaxSpeed))
			w.Step()
			if got := groundgoldens.Vector(e.Pos); got != expected || w.Tick != uint64(i+1) {
				return i + 1, got
			}
		}
		return 0, groundgoldens.Vector{}
	}
	for _, row := range f.Cases {
		if tick, got := replay(row, index); tick != 0 {
			t.Fatalf("%s tick %d: got %v, want %v", row.Name, tick, got, row.Positions[tick-1])
		}
	}
	fresh, err := groundgoldens.RuinBytes(bytes.NewReader(layout))
	if err != nil || !bytes.Equal(raw, fresh) {
		t.Fatalf("regenerate ruin_step_goldens.json (generator error: %v)", err)
	}

	// Negative control: translate just the first monolith in the server copy.
	for i := range points[0] {
		points[0][i][0] += 200
	}
	shifted, err := sim.NewRuins(points)
	if err != nil {
		t.Fatal(err)
	}
	tick, got := replay(f.Cases[0], shifted)
	if tick != 7 || got != (groundgoldens.Vector{X: 6759}) {
		t.Fatalf("one-sided shift should break walk-face at tick 7, got tick %d at %v", tick, got)
	}
	t.Logf("one-sided control: walk-face tick %d got %v, expected %v", tick, got, f.Cases[0].Positions[tick-1])
}
