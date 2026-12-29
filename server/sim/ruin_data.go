package sim

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
)

// ReadFootprints reads the versioned export of the client's authored world.
// Reject incompatible layouts at startup instead of silently running flat.
func ReadFootprints(r io.Reader) ([]Footprint, error) {
	const limit = 1 << 20
	data, err := io.ReadAll(io.LimitReader(r, limit+1))
	if err != nil {
		return nil, err
	}
	if len(data) > limit || !json.Valid(data) {
		return nil, fmt.Errorf("sim: invalid ruin data or over %d bytes", limit)
	}
	var layout struct {
		Version  int          `json:"version"`
		Seed     int          `json:"seed"`
		Polygons [][][]*int64 `json:"polygons"`
	}
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&layout); err != nil {
		return nil, fmt.Errorf("sim: decode ruins: %w", err)
	}
	if layout.Version != 1 || layout.Seed != 1409 || len(layout.Polygons) == 0 || len(layout.Polygons) > maxRuinCount {
		return nil, fmt.Errorf("sim: unsupported ruin layout (version %d, seed %d, count %d)", layout.Version, layout.Seed, len(layout.Polygons))
	}
	points := make([]Footprint, len(layout.Polygons))
	for i, ring := range layout.Polygons {
		for _, pair := range ring {
			// A fixed-size JSON array would silently pad/truncate a malformed pair.
			if len(pair) != 2 || pair[0] == nil || pair[1] == nil {
				return nil, fmt.Errorf("sim: invalid XZ pair in ruin %d", i)
			}
			points[i] = append(points[i], [2]int64{*pair[0], *pair[1]})
		}
	}
	return points, nil
}
