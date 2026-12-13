// Package journaltest shares the historical reader contract and test fixtures.
package journaltest

import (
	"context"
	"errors"
	"reflect"
	"testing"

	"github.com/devantler-tech/world-at-ruin/server/internal/allocatorjournal"
	"github.com/devantler-tech/world-at-ruin/server/internal/savefixturetest"
	"github.com/devantler-tech/world-at-ruin/server/nakamastorage"
	"github.com/heroiclabs/nakama-common/api"
	"github.com/heroiclabs/nakama-common/runtime"
)

const fixtureAddress = "c3be3a401178b7bbc9e7df4140309335b7d5f06188f18c7c8dadcd2378e466e8"

// Binding supplies independently calculated fixture identities.
func Binding() allocatorjournal.JournalBinding {
	return allocatorjournal.JournalBinding{GenerationID: "generation-1", GenerationVersion: "source-version-1",
		MemberPodUIDs: []string{"pod-a", "pod-b"}, MemberSetDigest: "5452b4d6f907967c5ef74179a64c12ea48755828ccea8fc9aac8092faa3bfe0d",
		IncarnationID: "incarnation-1", Namespace: "trial", Fleet: "fleet", IssuedCount: 2,
		IssuedDigest: "4febaec6be92e850b2d08dd58cf55bb7e368994f597c35915286be3278f79226", Version: "journal-version-1"}
}

// Observation names the historical fields independently of the reader.
func Observation() allocatorjournal.JournalObservation {
	return allocatorjournal.JournalObservation{
		Binding: Binding(),
		Grants: []allocatorjournal.JournalGrant{
			{ActorUID: "pod-a", AttemptID: "attempt-a", Name: "zone-a", UID: "uid-a", SourceVersion: "resource-a"},
			{ActorUID: "pod-b", AttemptID: "attempt-b", Name: "zone-b", UID: "uid-b", SourceVersion: "resource-b"},
		},
	}
}

// V1JSON reads the calling package's original historical fixture bytes.
func V1JSON(t *testing.T) string {
	t.Helper()
	return string(savefixturetest.Read(t, "allocator_grant_journal")[0].Bytes)
}

// Reply supplies a storage read response and records the requested address.
type Reply struct {
	Rows  []*api.StorageObject
	Err   error
	After func()
	Reads []*runtime.StorageRead
}

// StorageRead is the sole storage capability exposed to the reader.
func (s *Reply) StorageRead(_ context.Context, reads []*runtime.StorageRead) ([]*api.StorageObject, error) {
	s.Reads = reads
	if s.After != nil {
		s.After()
	}
	return s.Rows, s.Err
}

// Row retains the private Nakama object metadata for boundary controls.
func Row(t *testing.T) *api.StorageObject {
	t.Helper()
	return &api.StorageObject{
		Collection: allocatorjournal.JournalCollection, Key: fixtureAddress, UserId: nakamastorage.SystemOwnerID,
		Version: "journal-version-1", Value: V1JSON(t),
	}
}

type reader interface {
	Load(context.Context) (allocatorjournal.JournalObservation, error)
}

// CheckReadable checks historical fields, the requested key and caller isolation.
func CheckReadable[R reader](t *testing.T, collection string, newReader func(allocatorjournal.JournalReaderConfig) (R, error)) {
	t.Helper()
	storage := &Reply{Rows: []*api.StorageObject{Row(t)}}
	binding := Binding()
	reader, err := newReader(allocatorjournal.JournalReaderConfig{Enabled: true, Storage: storage, Binding: binding})
	if err != nil {
		t.Fatal(err)
	}
	binding.MemberPodUIDs[0] = "caller-changed"
	got, err := reader.Load(context.Background())
	want := Observation()
	if err != nil || !reflect.DeepEqual(got, want) {
		t.Fatalf("lossy journal: %#v %v", got, err)
	}
	if len(storage.Reads) != 1 || storage.Reads[0].Collection != collection || storage.Reads[0].Key != fixtureAddress || storage.Reads[0].UserID != "" {
		t.Fatal("reader did not request the exact private system-owned key")
	}
	got.Binding.MemberPodUIDs[0], got.Grants[0].UID = "changed", "changed"
	again, err := reader.Load(context.Background())
	if err != nil || !reflect.DeepEqual(again, want) {
		t.Fatal("caller mutated reader expectations or later observation")
	}
}

// CheckDefaultOff verifies the disabled error and absence of a storage read.
func CheckDefaultOff[R reader](t *testing.T, disabled error, newReader func(allocatorjournal.JournalReaderConfig) (R, error)) {
	t.Helper()
	storage := &Reply{}
	if _, err := newReader(allocatorjournal.JournalReaderConfig{Storage: storage, Binding: Binding()}); !errors.Is(err, disabled) {
		t.Fatal(err)
	}
	if storage.Reads != nil {
		t.Fatal("disabled reader touched storage")
	}
}
