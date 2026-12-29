package main

import (
	"errors"
	"os"
	"path/filepath"

	"github.com/devantler-tech/world-at-ruin/server/sim"
)

type movementOptions struct {
	enabled   bool
	holdTicks uint64
}

func (m movementOptions) validate(listening, minting bool) error {
	if m.enabled && (!listening || minting || m.holdTicks == 0 || m.holdTicks > 300) {
		return errors.New("movement intents: require -listen, no token minting, and -movement-hold-ticks in 1..300")
	}
	return nil
}

// configureRuins installs the shared layout once, before the first tick.
// Only the operator's command line can select a file.
func configureRuins(w *sim.World, path string) error {
	if path == "" {
		return nil
	}
	file, err := os.Open(filepath.Clean(path))
	if err != nil {
		return err
	}
	points, err := sim.ReadFootprints(file)
	if err = errors.Join(err, file.Close()); err != nil {
		return err
	}
	w.Ruins, err = sim.NewRuins(points)
	return err
}
