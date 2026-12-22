package allocatorjournal_test

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"reflect"
	"strings"
	"testing"

	"github.com/devantler-tech/world-at-ruin/server/internal/allocatorjournal"
	"github.com/devantler-tech/world-at-ruin/server/internal/allocatorjournal/journaltest"
	"github.com/heroiclabs/nakama-common/api"
)

// TestJournalLoadKeepsEveryShippedSchemaReadable exercises the real reader on the historical fixture.
func TestJournalLoadKeepsEveryShippedSchemaReadable(t *testing.T) {
	journaltest.CheckReadable(t, allocatorjournal.JournalCollection, allocatorjournal.NewJournalReader)
}

// TestJournalDefaultOffNeverReads ensures the reader only accesses storage after opt-in.
func TestJournalDefaultOffNeverReads(t *testing.T) {
	journaltest.CheckDefaultOff(t, allocatorjournal.ErrDisabled, allocatorjournal.NewJournalReader)
}

// TestJournalRefusesUnboundConstruction prevents adopting missing, noncanonical
// or unbounded caller expectations as a recovery identity.
func TestJournalRefusesUnboundConstruction(t *testing.T) {
	for _, change := range []func(*allocatorjournal.JournalBinding){
		func(b *allocatorjournal.JournalBinding) { b.IncarnationID = "" }, func(b *allocatorjournal.JournalBinding) { b.GenerationID = "" },
		func(b *allocatorjournal.JournalBinding) { b.GenerationVersion = "*" }, func(b *allocatorjournal.JournalBinding) { b.Version = "*" },
		func(b *allocatorjournal.JournalBinding) { b.MemberPodUIDs[0] = "pod-b" }, func(b *allocatorjournal.JournalBinding) { b.MemberPodUIDs = nil },
		func(b *allocatorjournal.JournalBinding) { b.MemberSetDigest = strings.Repeat("0", 64) }, func(b *allocatorjournal.JournalBinding) { b.IssuedDigest = "UPPER" },
		func(b *allocatorjournal.JournalBinding) { b.IssuedCount = -1 }, func(b *allocatorjournal.JournalBinding) { b.IssuedCount = 257 },
		func(b *allocatorjournal.JournalBinding) { b.Namespace = "bad/namespace" }, func(b *allocatorjournal.JournalBinding) { b.Fleet = "" },
	} {
		binding := journaltest.Binding()
		change(&binding)
		if _, err := allocatorjournal.NewJournalReader(allocatorjournal.JournalReaderConfig{Enabled: true, Storage: &journaltest.Reply{}, Binding: binding}); !errors.Is(err, allocatorjournal.ErrInvalid) {
			t.Fatalf("bad binding accepted: %#v %v", binding, err)
		}
	}
	if _, err := allocatorjournal.NewJournalReader(allocatorjournal.JournalReaderConfig{Enabled: true, Binding: journaltest.Binding()}); !errors.Is(err, allocatorjournal.ErrInvalid) {
		t.Fatal("nil storage accepted")
	}
}

// TestJournalReadFailuresNeverReturnPartialObservation ensures plausible rows
// alongside failure, cancellation or foreign metadata cannot count as evidence.
func TestJournalReadFailuresNeverReturnPartialObservation(t *testing.T) {
	for _, fault := range []string{"missing", "duplicate-row", "nil-row", "collection", "key", "owner", "read-permission", "write-permission", "version", "error-with-row", "canceled-before", "canceled-after"} {
		t.Run(fault, func(t *testing.T) {
			row := journaltest.Row(t)
			storage := &journaltest.Reply{Rows: []*api.StorageObject{row}}
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			switch fault {
			case "missing":
				storage.Rows = nil
			case "duplicate-row":
				storage.Rows = append(storage.Rows, row)
			case "nil-row":
				storage.Rows = []*api.StorageObject{nil}
			case "collection":
				row.Collection = "foreign"
			case "key":
				row.Key = "foreign"
			case "owner":
				row.UserId = "11111111-1111-4111-8111-111111111111"
			case "read-permission":
				row.PermissionRead = 1
			case "write-permission":
				row.PermissionWrite = 1
			case "version":
				row.Version = "another-journal-version"
			case "error-with-row":
				storage.Err = errors.New("private backing-storage diagnostic")
			case "canceled-before":
				cancel()
			case "canceled-after":
				storage.After = cancel
			}
			reader, err := allocatorjournal.NewJournalReader(allocatorjournal.JournalReaderConfig{Enabled: true, Storage: storage, Binding: journaltest.Binding()})
			if err != nil {
				t.Fatal(err)
			}
			got, err := reader.Load(ctx)
			if !errors.Is(err, allocatorjournal.ErrUnknown) || !reflect.DeepEqual(got, allocatorjournal.JournalObservation{}) || strings.Contains(err.Error(), "private") {
				t.Fatalf("partial data or leaked error: %#v %v", got, err)
			}
			if strings.HasPrefix(fault, "canceled") && !errors.Is(err, context.Canceled) {
				t.Fatal("cancellation identity lost")
			}
			if fault == "canceled-before" && storage.Reads != nil {
				t.Fatal("canceled reader called storage")
			}
		})
	}
}

// TestJournalRejectsAmbiguousOrIncompleteDocuments catches malformed nested
// JSON, independent-binding mismatches, and canonical-set loss or substitution.
func TestJournalRejectsAmbiguousOrIncompleteDocuments(t *testing.T) {
	raw := journaltest.V1JSON(t)
	cases := map[string]string{
		"outer-duplicate":  strings.Replace(raw, `"schema": 1`, `"schema": 1, "schema": 1`, 1),
		"outer-unknown":    strings.Replace(raw, `"schema": 1`, `"schema": 1, "receipt": true`, 1),
		"nested-duplicate": strings.Replace(raw, `"uid": "uid-a"`, `"uid": "uid-a", "uid": "uid-a"`, 1),
		"nested-unknown":   strings.Replace(raw, `"uid": "uid-a"`, `"uid": "uid-a", "authority": true`, 1),
		"nested-null":      strings.Replace(raw, `"uid": "uid-a"`, `"uid": null`, 1),
		"null-count":       strings.Replace(raw, `"grant_count": 2`, `"grant_count": null`, 1),
		"future":           strings.Replace(raw, `"schema": 1`, `"schema": 2`, 1),
		"fraction":         strings.Replace(raw, `"schema": 1`, `"schema": 1.0`, 1),
		"unicode":          strings.Replace(raw, `"uid-a"`, `"\ud800"`, 1),
		"lossy-utf8":       strings.Replace(raw, "uid-a", "uid-\xff", 1),
		"trailing":         raw + `{}`,
		"oversized":        raw + strings.Repeat(" ", 262145),
	}
	for _, field := range []string{"generation_id", "generation_source_version", "member_pod_uids", "member_set_digest", "authority_incarnation", "namespace", "fleet", "grant_count", "grant_set_digest", "grants"} {
		var doc map[string]any
		if err := json.Unmarshal([]byte(raw), &doc); err != nil {
			t.Fatal(err)
		}
		delete(doc, field)
		encoded, err := json.Marshal(doc)
		if err != nil {
			t.Fatal(err)
		}
		cases["missing-"+field] = string(encoded)
	}
	for _, change := range []struct {
		name   string
		mutate func(map[string]any)
	}{
		{"incarnation", func(d map[string]any) { d["authority_incarnation"] = "incarnation-2" }},
		{"generation", func(d map[string]any) { d["generation_id"] = "generation-2" }},
		{"generation-version", func(d map[string]any) { d["generation_source_version"] = "source-2" }},
		{"fleet", func(d map[string]any) { d["fleet"] = "another" }},
		{"namespace", func(d map[string]any) { d["namespace"] = "another" }},
		{"member-digest", func(d map[string]any) { d["member_set_digest"] = strings.Repeat("0", 64) }},
		{"members", func(d map[string]any) { d["member_pod_uids"] = []string{"pod-b", "pod-a"} }},
		{"null-grants", func(d map[string]any) { d["grants"] = nil }},
		{"omitted-grant", func(d map[string]any) { d["grants"] = journalArray(t, d["grants"])[:1]; d["grant_count"] = 1 }},
		{"reordered", func(d map[string]any) { g := journalArray(t, d["grants"]); g[0], g[1] = g[1], g[0] }},
		{"duplicate-uid", func(d map[string]any) { g := journalArray(t, d["grants"]); journalFields(t, g[1])["uid"] = "uid-a" }},
		{"duplicate-name", func(d map[string]any) { g := journalArray(t, d["grants"]); journalFields(t, g[1])["name"] = "zone-a" }},
		{"foreign-actor", func(d map[string]any) { journalFields(t, journalArray(t, d["grants"])[0])["actor_uid"] = "pod-foreign" }},
		{"changed-version", func(d map[string]any) {
			journalFields(t, journalArray(t, d["grants"])[0])["source_version"] = "different"
		}},
		{"changed-attempt", func(d map[string]any) { journalFields(t, journalArray(t, d["grants"])[0])["attempt_id"] = "different" }},
	} {
		var doc map[string]any
		if err := json.Unmarshal([]byte(raw), &doc); err != nil {
			t.Fatal(err)
		}
		change.mutate(doc)
		encoded, err := json.Marshal(doc)
		if err != nil {
			t.Fatal(err)
		}
		cases[change.name] = string(encoded)
	}
	for name, value := range cases {
		t.Run(name, func(t *testing.T) {
			row := journaltest.Row(t)
			row.Value = value
			reader, err := allocatorjournal.NewJournalReader(allocatorjournal.JournalReaderConfig{Enabled: true, Storage: &journaltest.Reply{Rows: []*api.StorageObject{row}}, Binding: journaltest.Binding()})
			if err != nil {
				t.Fatal(err)
			}
			got, err := reader.Load(context.Background())
			if !errors.Is(err, allocatorjournal.ErrUnknown) || !reflect.DeepEqual(got, allocatorjournal.JournalObservation{}) {
				t.Fatalf("incomplete journal accepted: %#v %v", got, err)
			}
		})
	}
}

// TestJournalIndependentBindingRejectsSelfConsistentOmission catches a reader
// that substitutes the stored row's own count/digest for external expectations.
func TestJournalIndependentBindingRejectsSelfConsistentOmission(t *testing.T) {
	row := journaltest.Row(t)
	var doc map[string]any
	if err := json.Unmarshal([]byte(row.GetValue()), &doc); err != nil {
		t.Fatal(err)
	}
	first := []allocatorjournal.JournalGrant{{ActorUID: "pod-a", AttemptID: "attempt-a", Name: "zone-a", UID: "uid-a", SourceVersion: "resource-a"}}
	raw, err := json.Marshal(first)
	if err != nil {
		t.Fatal(err)
	}
	digest := sha256.Sum256(append([]byte("world-at-ruin/allocator-issued-grants/v1\n"), raw...))
	doc["grants"], doc["grant_count"], doc["grant_set_digest"] = first, 1, hex.EncodeToString(digest[:])
	encoded, err := json.Marshal(doc)
	if err != nil {
		t.Fatal(err)
	}
	row.Value = string(encoded)
	reader, err := allocatorjournal.NewJournalReader(allocatorjournal.JournalReaderConfig{Enabled: true, Storage: &journaltest.Reply{Rows: []*api.StorageObject{row}}, Binding: journaltest.Binding()})
	if err != nil {
		t.Fatal(err)
	}
	if got, err := reader.Load(context.Background()); !errors.Is(err, allocatorjournal.ErrUnknown) || len(got.Grants) != 0 {
		t.Fatal("self-consistent omission replaced the independent complete set")
	}
}

// TestJournalBoundsAndUnicode preserves empty inventories and valid paired
// Unicode source versions, while refusing attempts the mutation cannot accept.
func TestJournalBoundsAndUnicode(t *testing.T) {
	for _, arm := range []string{"empty", "paired-unicode", "invalid-attempt"} {
		t.Run(arm, func(t *testing.T) {
			row := journaltest.Row(t)
			binding := journaltest.Binding()
			var doc map[string]any
			if err := json.Unmarshal([]byte(row.GetValue()), &doc); err != nil {
				t.Fatal(err)
			}
			grants := []allocatorjournal.JournalGrant{{ActorUID: "pod-a", AttemptID: "attempt-a", Name: "zone-a", UID: "uid-a", SourceVersion: "resource-a"}, {ActorUID: "pod-b", AttemptID: "attempt-b", Name: "zone-b", UID: "uid-b", SourceVersion: "resource-b"}}
			switch arm {
			case "empty":
				grants = []allocatorjournal.JournalGrant{}
			case "paired-unicode":
				grants[0].SourceVersion = "revision-😀"
			case "invalid-attempt":
				grants[0].AttemptID = "attempt.with.dot"
			}
			raw, err := json.Marshal(grants)
			if err != nil {
				t.Fatal(err)
			}
			digest := sha256.Sum256(append([]byte("world-at-ruin/allocator-issued-grants/v1\n"), raw...))
			binding.IssuedCount, binding.IssuedDigest = len(grants), hex.EncodeToString(digest[:])
			doc["grants"], doc["grant_count"], doc["grant_set_digest"] = grants, binding.IssuedCount, binding.IssuedDigest
			encoded, err := json.Marshal(doc)
			if err != nil {
				t.Fatal(err)
			}
			row.Value = strings.ReplaceAll(string(encoded), "😀", `\ud83d\ude00`)
			reader, err := allocatorjournal.NewJournalReader(allocatorjournal.JournalReaderConfig{Enabled: true, Storage: &journaltest.Reply{Rows: []*api.StorageObject{row}}, Binding: binding})
			if err != nil {
				t.Fatal(err)
			}
			got, err := reader.Load(context.Background())
			if arm == "invalid-attempt" {
				if !errors.Is(err, allocatorjournal.ErrUnknown) {
					t.Fatal("journal accepted an attempt that cannot prepare a mutation")
				}
				return
			}
			if err != nil || !reflect.DeepEqual(got.Grants, grants) {
				t.Fatalf("empty or Unicode inventory changed: %#v %v", got, err)
			}
		})
	}
}

// journalArray requires complete array-shaped fixture data before mutation.
func journalArray(t *testing.T, value any) []any {
	t.Helper()
	got, ok := value.([]any)
	if !ok {
		t.Fatal("fixture grants must be an array")
	}
	return got
}

// journalFields requires complete object-shaped fixture data before mutation.
func journalFields(t *testing.T, value any) map[string]any {
	t.Helper()
	got, ok := value.(map[string]any)
	if !ok {
		t.Fatal("fixture grant must be an object")
	}
	return got
}
