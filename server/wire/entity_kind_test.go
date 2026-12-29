package wire

import (
	"encoding/hex"
	"encoding/json"
	"errors"
	"os"
	"reflect"
	"testing"

	"github.com/devantler-tech/world-at-ruin/server/sim"
)

// Godot reads these same four frames in movement_wire_test.gd. The delta is
// applicable to the join, with a player entering as the other player leaves.
func TestEntityKindGoldens(t *testing.T) {
	raw, err := os.ReadFile("../../client/tests/data/entity_kind_goldens.json")
	if err != nil {
		t.Fatal(err)
	}
	var frames map[string]string
	if err := json.Unmarshal(raw, &frames); err != nil {
		t.Fatal(err)
	}
	const v = EntityKindVersion
	check := func(name string, want Message, frame []byte, encodeErr error) {
		t.Helper()
		if encodeErr != nil || hex.EncodeToString(frame) != frames[name] {
			t.Fatalf("%s encoded as %x: %v", name, frame, encodeErr)
		}
		if got, err := Decode(frame); err != nil || !reflect.DeepEqual(got, want) {
			t.Fatalf("%s decoded as %+v: %v", name, got, err)
		}
		for i := range frame {
			if _, err := Decode(frame[:i]); !errors.Is(err, ErrTruncated) {
				t.Fatalf("%s cut at %d: %v", name, i, err)
			}
		}
		if _, err := Decode(append(frame, 0)); !errors.Is(err, ErrTrailing) {
			t.Fatalf("%s with trailing byte: %v", name, err)
		}
	}

	s := sim.Snapshot{Tick: 600, Observer: 1, Entities: []sim.EntityState{
		{ID: 2, Pos: sim.Vec3{X: -5000, Z: 12345}, Radius: 300, Kind: sim.EntityCreature},
		{ID: 3, Pos: sim.Vec3{Y: 4000, Z: -20000}, Radius: 400, Kind: sim.EntityPlayer},
	}}
	b, err := EncodeSnapshotVersion(s, v)
	check("snapshot", Message{Version: v, Kind: KindSnapshot, Snapshot: s}, b, err)
	d := sim.SnapshotDelta{Tick: 601,
		Entered: []sim.EntityState{{ID: 4, Pos: sim.Vec3{X: 1, Y: -2, Z: 3}, Radius: 500, Kind: sim.EntityPlayer}},
		Moved:   []sim.EntityState{{ID: 2, Pos: sim.Vec3{X: -5100, Z: 12400}, Radius: 300, Kind: sim.EntityCreature}},
		Left:    []sim.EntityID{3},
	}
	b, err = EncodeSnapshotDeltaVersion(d, v)
	check("delta", Message{Version: v, Kind: KindSnapshotDelta, Delta: d}, b, err)
	i := MovementIntent{Sequence: 7, X: -600, Z: 800, Sprint: true}
	b, err = EncodeIntentVersion(i, v)
	check("intent", Message{Version: v, Kind: KindIntent, Intent: i}, b, err)
	a := MovementAck{AppliedSequence: 7, Tick: 601, Pos: sim.Vec3{X: 9, Z: -1}}
	b, err = EncodeMovementAckVersion(a, v)
	check("ack", Message{Version: v, Kind: KindMovementAck, Ack: a}, b, err)
}

func TestUnknownEntityKindRetainsFollowingStateAndCast(t *testing.T) {
	s := sim.Snapshot{Tick: 2, Entities: []sim.EntityState{
		{ID: 7, Kind: 255}, {ID: 8, Kind: sim.EntityPlayer},
	}, Casts: []sim.ActiveCast{{
		Caster: 7, Shape: sim.CircleTelegraph(sim.Vec3{}, 800), StartTick: 1, ResolveTick: 3,
	}}}
	b, err := EncodeSnapshotVersion(s, EntityKindVersion)
	if err != nil {
		t.Fatal(err)
	}
	if got, err := Decode(b); err != nil || !reflect.DeepEqual(got.Snapshot, s) {
		t.Fatalf("future kind affected state: %+v, %v", got, err)
	}
	for _, v := range []uint16{LegacyVersion, Version, MovementVersion} {
		b, err := EncodeSnapshotVersion(s, v)
		if err != nil {
			t.Fatal(err)
		}
		got, err := Decode(b)
		if err != nil || len(got.Snapshot.Entities) != 2 || got.Snapshot.Entities[0].Kind != 0 || got.Snapshot.Entities[1].Kind != 0 {
			t.Fatalf("v%d carried an entity kind: %+v, %v", v, got, err)
		}
	}
}
