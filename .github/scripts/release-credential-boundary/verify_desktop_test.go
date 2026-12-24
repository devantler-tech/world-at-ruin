package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// TestDesktopBootCannotBeSwitchedOff changes the maintained workflow in the ways
// that would publish a Windows or Linux build nobody started.
func TestDesktopBootCannotBeSwitchedOff(t *testing.T) {
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("resolve test source path")
	}
	raw, err := os.ReadFile(filepath.Join(filepath.Dir(source), "..", "..", "workflows", "cd.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	workflow := string(raw)
	start := strings.Index(workflow, "\n  verify-desktop:\n")
	end := strings.Index(workflow, "\n  attach-release:\n")
	if start < 0 || end < start {
		t.Fatal("verify-desktop is not where this test expects it")
	}
	const bootStep = "      - name: 🚦 Verify the build boots AND reports the release version\n"
	for _, change := range []struct{ name, old, replacement string }{
		{"unchanged", "", ""},
		{"boot step skipped", bootStep, bootStep + "        if: false\n"},
		{"boot failure ignored", bootStep, bootStep + "        continue-on-error: true\n"},
		{"job failure ignored", "    timeout-minutes: 15\n", "    timeout-minutes: 15\n    continue-on-error: true\n"},
		{"Windows dropped", "          - platform: Windows\n            runner: windows-latest\n", ""},
		{"version not checked", "BOOT_OK v${VERSION} ", "BOOT_OK "},
		{"write permission", "      contents: read ", "      contents: write "},
	} {
		t.Run(change.name, func(t *testing.T) {
			job := workflow[start:end]
			if change.old != "" {
				if !strings.Contains(job, change.old) {
					t.Fatalf("the workflow no longer contains %q", change.old)
				}
				job = strings.Replace(job, change.old, change.replacement, 1)
			}
			document, err := loadFixture(t, workflow[:start]+job+workflow[end:])
			if err != nil {
				t.Fatal(err)
			}
			err = document.validate()
			if change.old == "" && err != nil {
				t.Fatalf("the maintained workflow must pass: %v", err)
			}
			if change.old != "" && err == nil {
				t.Fatal("the check accepted a release without a proven boot")
			}
		})
	}
	for _, entry := range []string{"        verify-desktop,\n", "            ${{ needs.verify-desktop.result }}\n"} {
		if strings.Count(workflow, entry) != 1 {
			t.Fatalf("expected one %q", entry)
		}
		document, err := loadFixture(t, strings.Replace(workflow, entry, "", 1))
		if err != nil {
			t.Fatal(err)
		}
		if document.validate() == nil {
			t.Fatalf("the check accepted required checks without %q", entry)
		}
	}
}
