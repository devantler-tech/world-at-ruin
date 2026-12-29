package main

import (
	"testing"

	"github.com/devantler-tech/world-at-ruin/server/sim"
)

func TestZoneRuinSetting(t *testing.T) {
	for _, path := range []string{"", "../../../client/registries/ruin_footprints.json"} {
		w := sim.NewWorld(sim.DemoBounds)
		if err := configureRuins(w, path); err != nil {
			t.Fatal(err)
		}
		e := w.Add(sim.Entity{ID: 1, Pos: sim.Vec3{X: 6600}, MaxSpeed: 4000, Radius: 300})
		w.SetIntent(e.ID, sim.Vec3{X: -4000})
		w.Step()
		want := int64(6467)
		if path != "" {
			want = 6559 // eastern face of the first shrine stone, plus radius
		}
		if e.Pos.X != want {
			t.Fatalf("path %q: got %d, want %d", path, e.Pos.X, want)
		}
	}
	for _, path := range []string{"missing-ruins.json", "../../../client/tests/data/ground_step_goldens.json"} {
		if configureRuins(sim.NewDemoWorld(), path) == nil {
			t.Errorf("accepted %q", path)
		}
	}
}
