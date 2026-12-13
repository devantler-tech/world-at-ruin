package gameservercommit

import (
	"context"
	"errors"
	"reflect"
	"testing"

	"github.com/devantler-tech/world-at-ruin/server/internal/allocatorjournal/journaltest"
)

// TestJournalLoadKeepsEveryShippedSchemaReadable exercises both compatibility entrypoints.
func TestJournalLoadKeepsEveryShippedSchemaReadable(t *testing.T) {
	journaltest.CheckReadable(t, JournalCollection, NewJournalReader)
	decoded, err := decodeJournal(journaltest.V1JSON(t))
	want := journaltest.Observation()
	decoded.Binding.Version = want.Binding.Version
	if err != nil || !reflect.DeepEqual(decoded, want) {
		t.Fatal("compatibility decoder lost historical fields")
	}
}

// TestJournalDefaultOffNeverReads checks the compatibility error and storage contract.
func TestJournalDefaultOffNeverReads(t *testing.T) {
	journaltest.CheckDefaultOff(t, ErrDisabled, NewJournalReader)
}

func TestJournalCompatibilityErrors(t *testing.T) {
	for _, fault := range []error{errors.New("private storage failure"), context.Canceled, context.DeadlineExceeded} {
		storage := &journaltest.Reply{Err: fault}
		reader, err := NewJournalReader(JournalReaderConfig{Enabled: true, Storage: storage, Binding: journaltest.Binding()})
		if err != nil {
			t.Fatal(err)
		}
		got, err := reader.Load(context.Background())
		if !errors.Is(err, ErrUnknown) || !reflect.DeepEqual(got, JournalObservation{}) {
			t.Fatal("compatibility error changed")
		}
		if errors.Is(fault, context.Canceled) || errors.Is(fault, context.DeadlineExceeded) {
			if !errors.Is(err, fault) {
				t.Fatal("caller cancellation identity lost")
			}
		}
	}
	if _, err := NewJournalReader(JournalReaderConfig{Enabled: true}); !errors.Is(err, ErrInvalid) {
		t.Fatal("invalid construction identity lost")
	}
}
