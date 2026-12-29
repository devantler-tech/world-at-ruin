package groundgoldens

import (
	"encoding/json"
	"io"

	"github.com/devantler-tech/world-at-ruin/server/sim"
)

// RuinCase holds one direction for the length of Positions. Each vector is
// the authoritative centre at the end of one tick, in millimetres.
type RuinCase struct {
	Name      string   `json:"name"`
	Initial   Vector   `json:"initial"`
	Sample    Sample   `json:"sample"`
	Positions []Vector `json:"positions"`
}

// RuinFixture uses actual collision geometry, including the wall outside the
// small demonstration zone. Only the test world's bounds are enlarged.
type RuinFixture struct {
	Version int        `json:"version"`
	Spec    Spec       `json:"spec"`
	Radius  int64      `json:"radius_mm"`
	Cases   []RuinCase `json:"cases"`
}

// RuinBytes captures World.Step on the shared layout. The socket test replays
// with the production intent converter, independently of direction here.
func RuinBytes(r io.Reader) ([]byte, error) {
	points, err := sim.ReadFootprints(r)
	if err != nil {
		return nil, err
	}
	index, err := sim.NewRuins(points)
	if err != nil {
		return nil, err
	}
	cfg := spec(4000)
	cfg.CollisionMode, cfg.HoldTicks = "ruins_v1", 3
	cfg.MinX, cfg.MinZ, cfg.MaxX, cfg.MaxZ = -100000, -100000, 100000, 100000
	fixture := RuinFixture{Version: 1, Spec: cfg, Radius: 300}
	record := func(name string, x, z int64, sample Sample, ticks int) {
		row := RuinCase{Name: name, Initial: Vector{X: x, Z: z}, Sample: sample}
		w := sim.NewWorld(sim.Bounds{Min: sim.Vec3{X: cfg.MinX, Z: cfg.MinZ}, Max: sim.Vec3{X: cfg.MaxX, Y: cfg.MaxY, Z: cfg.MaxZ}})
		w.Ruins = index
		e := w.Add(sim.Entity{ID: 1, Pos: sim.Vec3{X: x, Z: z}, MaxSpeed: cfg.MaxSpeedMMPerS, Radius: fixture.Radius})
		v := direction(cfg.MaxSpeedMMPerS, sample).Velocity
		for range ticks {
			w.SetIntent(e.ID, sim.Vec3{X: v.X, Z: v.Z})
			w.Step()
			row.Positions = append(row.Positions, vector(e.Pos))
		}
		fixture.Cases = append(fixture.Cases, row)
	}
	record("walk-face", 7200, 0, Sample{X: -1000}, 14)
	record("sprint-face", 7200, 0, Sample{X: -1000, Sprint: true}, 9)
	record("round-corner", 6900, 1091, Sample{X: -707, Z: -707, Sprint: true}, 10)
	// Approach the break between two wall sections along the wall normal.
	record("narrow-gap", 45452, -10446, Sample{X: -590, Z: -807, Sprint: true}, 16)
	record("wall-slide", 43500, -9600, Sample{X: 400, Z: -910, Sprint: true}, 16)
	record("inside", 6000, 0, Sample{X: -1000}, 4)
	record("negative-cell", -4000, -2200, Sample{X: -1000, Sprint: true}, 12)
	raw, err := json.MarshalIndent(fixture, "", "  ")
	if err != nil {
		return nil, err
	}
	return append(raw, '\n'), nil
}
