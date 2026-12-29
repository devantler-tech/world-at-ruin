package sim

// Replication snapshots turn area-of-interest (aoi.go) — which entities each
// observer is told about — into the actual payload a networking layer (a later
// child of the server-foundation epic) serializes and sends: what state each
// observer needs, and what changed since the last tick. AoI answers membership;
// the snapshot answers state.
//
// Two shapes, both read-only and both built on Interest:
//
//   - A full Snapshot is the whole replicated state an observer should hold this
//     tick — each in-interest entity's id, position, radius and optional kind.
//   - A SnapshotDelta is the minimal per-tick update: who ENTERED interest (with
//     their state, to spawn on the client), whose state changed while in
//     interest (MOVED, including a change of kind at rest), and who LEFT
//     (by id, to despawn). Unchanged entities cost no bandwidth.
//
// Like AoI and the tick core, everything here is deterministic and integer-only:
// it reads the same stable ascending-ID order and copies integer fields, so the
// same world yields the same snapshot and the same delta stream on every host.
// None of it is part of Step, so it cannot move the movement golden.

import "sort"

// EntityKind is a server-owned presentation hint. Zero denotes an untyped
// actor or a retained observer whose state records carry no kind.
type EntityKind uint8

const (
	EntityCreature EntityKind = 1
	EntityPlayer   EntityKind = 2
)

// EntityState is the replicated state of one entity: the fields a remote client
// needs to represent it. It is a pure value type (no pointers), so two states
// compare equal with == exactly when every replicated field matches — which is
// what lets the delta tracker detect a state change cheaply.
type EntityState struct {
	ID     EntityID
	Pos    Vec3
	Radius int64
	Kind   EntityKind
}

// Snapshot is the authoritative replicated state a single observer should hold
// after a given tick: the tick number plus the state of every entity in the
// observer's area-of-interest, in ascending-EntityID order. It excludes the
// observer itself (matching Interest); the observer's own reconciliation state
// is a separate replication concern (a later child). It is built read-only from
// world state, never in Step, so it cannot move a golden.
type Snapshot struct {
	Tick     uint64
	Observer EntityID
	Entities []EntityState // ascending ID, in-interest, excludes the observer
	Casts    []ActiveCast  // ascending caster ID, caster is in-interest
}

// Snapshot returns the observer's full replication snapshot for the current
// tick. It is a pure function of world state: the entities come from Interest
// (ascending-ID, boundary-inclusive, self-excluded), so the snapshot is
// deterministic and independent of map iteration order. An unknown observer, or
// one with no interest, yields a snapshot with no entities.
func (w *World) Snapshot(observer EntityID) Snapshot {
	interest := w.Interest(observer)
	s := Snapshot{Tick: w.Tick, Observer: observer}
	if len(interest) == 0 {
		return s
	}
	s.Entities = make([]EntityState, 0, len(interest))
	activeByCaster := make(map[EntityID]ActiveCast, len(w.casts))
	for _, cast := range w.casts {
		activeByCaster[cast.Caster] = cast
	}
	// Project before tracking changes. A control transfer alone must update
	// a typed observer even at rest, and cost an untyped observer no bytes.
	typed := w.ents[observer].ReplicateKinds
	for _, id := range interest {
		e := w.ents[id]
		state := EntityState{ID: id, Pos: e.Pos, Radius: e.Radius}
		if typed {
			state.Kind = e.Kind
		}
		s.Entities = append(s.Entities, state)
		if cast, active := activeByCaster[id]; active {
			s.Casts = append(s.Casts, cast)
		}
	}
	return s
}

// SnapshotDelta is the minimal per-tick replication update for one observer:
// entities that just ENTERED interest (spawn them, with their state), entities
// still in interest whose replicated state CHANGED (update them, with the new
// state), and entities that LEFT interest (despawn them, by id). All three are
// in ascending EntityID order. An in-interest entity whose state is unchanged
// appears in none of them — the bandwidth win over resending a full snapshot.
type SnapshotDelta struct {
	Tick         uint64
	Entered      []EntityState
	Moved        []EntityState
	Left         []EntityID
	StartedCasts []ActiveCast // ascending caster ID
	EndedCasts   []EntityID   // ascending caster ID
}

// Empty reports whether the delta carries no changes at all, so a caller can
// skip sending anything for this observer this tick.
func (d SnapshotDelta) Empty() bool {
	return len(d.Entered) == 0 && len(d.Moved) == 0 && len(d.Left) == 0 &&
		len(d.StartedCasts) == 0 && len(d.EndedCasts) == 0
}

// SnapshotTracker follows one observer's replication snapshot across ticks and
// reports the delta each tick. It holds the observer's last snapshot state and
// does no I/O; call Update once per tick (after Step) with the same observer and
// it stays deterministic. It is the state-level companion to InterestTracker:
// where that reports interest-set membership changes, this reports the entity
// STATE the client must apply — spawn, update and despawn — in one pass.
type SnapshotTracker struct {
	observer  EntityID
	prev      map[EntityID]EntityState
	prevCasts map[EntityID]ActiveCast
}

// NewSnapshotTracker returns a tracker for the given observer with an empty
// prior snapshot, so its first Update reports every in-interest entity as
// entered and nothing as moved or left.
func NewSnapshotTracker(observer EntityID) *SnapshotTracker {
	return &SnapshotTracker{
		observer:  observer,
		prev:      make(map[EntityID]EntityState),
		prevCasts: make(map[EntityID]ActiveCast),
	}
}

// Update recomputes the observer's snapshot from the world's current state and
// returns the delta since the previous call: entities newly in interest
// (entered, with state), entities still in interest whose replicated state
// changed (moved, with new state), and entities no longer in interest (left, by
// id). Entered and Moved are drawn from the ascending snapshot, so they are
// ascending without a re-sort; Left is drained from a map and sorted. Update is
// a pure function of world state plus the tracker's own prior snapshot, so
// replaying the same tick sequence yields the same delta stream on every host.
func (t *SnapshotTracker) Update(w *World) SnapshotDelta {
	snap := w.Snapshot(t.observer)
	d := SnapshotDelta{Tick: snap.Tick}
	next := make(map[EntityID]EntityState, len(snap.Entities))
	for _, es := range snap.Entities { // ascending ID
		next[es.ID] = es
		switch prev, was := t.prev[es.ID]; {
		case !was:
			d.Entered = append(d.Entered, es)
		case prev != es:
			d.Moved = append(d.Moved, es)
		}
	}
	for id := range t.prev {
		if _, still := next[id]; !still {
			d.Left = append(d.Left, id)
		}
	}
	nextCasts := make(map[EntityID]ActiveCast, len(snap.Casts))
	for _, cast := range snap.Casts { // ascending caster ID
		nextCasts[cast.Caster] = cast
		prev, was := t.prevCasts[cast.Caster]
		if !was || prev != cast {
			d.StartedCasts = append(d.StartedCasts, cast)
		}
		if was && prev != cast {
			d.EndedCasts = append(d.EndedCasts, cast.Caster)
		}
	}
	for caster := range t.prevCasts {
		if _, still := nextCasts[caster]; !still {
			d.EndedCasts = append(d.EndedCasts, caster)
		}
	}
	t.prev = next
	t.prevCasts = nextCasts
	// Left is drained from a map, whose iteration order Go randomises, so sort it
	// to stay deterministic. Entered and Moved are already ascending.
	sort.Slice(d.Left, func(i, j int) bool { return d.Left[i] < d.Left[j] })
	sort.Slice(d.EndedCasts, func(i, j int) bool { return d.EndedCasts[i] < d.EndedCasts[j] })
	return d
}
