package sim

import (
	"strings"
	"testing"
)

func TestReadFootprints(t *testing.T) {
	const good = `{"version":1,"seed":1409,"polygons":[[[0,0],[1,0],[0,1]]]}`
	if _, err := ReadFootprints(strings.NewReader(good)); err != nil {
		t.Fatal(err)
	}
	for _, bad := range []string{
		strings.Replace(good, ":1,", ":2,", 1),
		strings.Replace(good, "1409", "0", 1),
		strings.Replace(good, "[0,0]", "[0]", 1),
		strings.Replace(good, "[0,0]", "[0,0,0]", 1),
		strings.Replace(good, "[0,0]", "[null,0]", 1),
		strings.Replace(good, "[0,0]", "[0.5,0]", 1),
		strings.Replace(good, "{", `{"height":1,`, 1),
		good + "{}", good + strings.Repeat(" ", 1<<20),
	} {
		if _, err := ReadFootprints(strings.NewReader(bad)); err == nil {
			t.Errorf("accepted %.80s", bad)
		}
	}
}

// The trial client uses the joined demo actor's radius and sprint speed.
// Wire v3 does not distribute these values. Keep both fixture copies explicit.
func TestRuinDemoActors(t *testing.T) {
	w := NewDemoWorld()
	for i, want := range [][2]int64{{4000, 300}, {6000, 300}, {2500, 400}} {
		e := w.Get(EntityID(i + 1))
		if e == nil || e.MaxSpeed != want[0] || e.Radius != want[1] {
			t.Fatalf("demo actor %d drifted from PredictedBody.configure_demo", i+1)
		}
	}
}
