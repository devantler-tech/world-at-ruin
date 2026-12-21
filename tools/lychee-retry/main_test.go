package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func TestFundingFallbackVerifiesOnlyTheForbiddenFundingPage(t *testing.T) {
	funding := link{URL: jscpdFundingPage}
	funding.Status.Code = http.StatusForbidden
	missing := funding
	missing.Status.Code = http.StatusNotFound
	other := funding
	other.URL = "https://opencollective.com/another-project"

	calls := 0
	remaining := verifyFundingPage([]link{funding, missing, other}, func() bool {
		calls++
		return true
	})
	if calls != 1 || len(remaining) != 2 || remaining[0] != missing || remaining[1] != other {
		t.Fatalf("unexpected lookup count or remaining failures: %d / %v", calls, remaining)
	}
	if remaining := verifyFundingPage([]link{funding}, func() bool { return false }); len(remaining) != 1 {
		t.Fatal("an unverified funding page disappeared from the failures")
	}
}

func TestFundingCollectiveLookupRequiresTheExpectedAccount(t *testing.T) {
	valid := `{"data":{"account":{"slug":"jscpd","type":"COLLECTIVE"}}}`
	for _, trial := range []struct {
		name   string
		body   string
		status int
		want   bool
	}{
		{"verified collective", valid, http.StatusOK, true},
		{"other collective", strings.Replace(valid, "jscpd", "other", 1), http.StatusOK, false},
		{"GraphQL errors", `{"data":{"account":{"slug":"jscpd","type":"COLLECTIVE"}},"errors":[{}]}`, http.StatusOK, false},
		{"HTML response", "<html>Access denied</html>", http.StatusOK, false},
		{"forbidden API", valid, http.StatusForbidden, false},
		{"API redirect", valid, http.StatusFound, false},
	} {
		t.Run(trial.name, func(t *testing.T) {
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.Method != http.MethodPost || r.Header.Get("Authorization") != "" {
					t.Error("funding lookup must be a public GraphQL query")
				}
				w.Header().Set("Content-Type", "application/json")
				w.Header().Set("Location", "/elsewhere")
				w.WriteHeader(trial.status)
				_, _ = w.Write([]byte(trial.body))
			}))
			defer server.Close()
			if got := checkFundingCollective(server.URL); got != trial.want {
				t.Fatalf("verified account = %t, want %t", got, trial.want)
			}
		})
	}
}

// Rebuilding citations must preserve the URI returned by native extraction,
// including entity-looking query values and numeric references in fragments.
func TestCitationRoundTripPreservesEntities(t *testing.T) {
	dir := t.TempDir()
	source := filepath.Join(dir, "links.md")
	if err := os.WriteFile(source, []byte("[Literal entity](<http://127.0.0.1:9876/?first=1&amp;amp;second=2#part&amp;#38;tail>)\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	const want = "http://127.0.0.1:9876/?first=1&amp;second=2#part&#38;tail"
	verify := func(path string) {
		t.Helper()
		output, err := exec.Command("lychee", "--dump", "--", path).CombinedOutput()
		if err != nil || strings.TrimSpace(string(output)) != want {
			t.Fatalf("URI round trip = %q, want %q: %v", output, want, err)
		}
	}
	verify(source)
	for _, makeInput := range []func() (string, error){
		func() (string, error) { return extract(nil, []string{source}) },
		func() (string, error) { return retryInput(map[string]bool{want: true}) },
	} {
		path, err := makeInput()
		if err != nil {
			t.Fatal(err)
		}
		defer os.Remove(path)
		verify(path)
	}
}

// A corrupt vendor report must not turn unchecked links into a successful gate.
func TestValidatorReportsFailClosed(t *testing.T) {
	valid := `{"total":1,"unique":1,"successful":1,"errors":0,"unknown":0,"unsupported":0,"timeouts":0,"excludes":0,"error_map":{},"success_map":{"README.md":[{"url":"https://example.com/","status":{"text":"200 OK","code":200}}]},"timeout_map":{},"excluded_map":{},"detailed_stats":true}`
	for _, test := range []struct {
		name, body string
		wantError  bool
	}{
		{"complete success", valid, false},
		{"missing fields", `{}`, true},
		{"malformed", `not-json`, true},
		{"unchecked link", strings.Replace(valid, `"successful":1`, `"successful":0`, 1), true},
		{"negative counts", strings.Replace(valid, `"total":1`, `"total":-1`, 1), true},
		{"empty success map", strings.Replace(valid, `"README.md":[{"url":"https://example.com/","status":{"text":"200 OK","code":200}}]`, ``, 1), true},
		{"hidden failure", strings.Replace(valid, `"error_map":{}`, `"error_map":{"README.md":[{"url":"https://example.com/missing","status":{"text":"404 Not Found","code":404}}]}`, 1), true},
		{"unknown observation", strings.Replace(valid, `"unknown":0`, `"unknown":1`, 1), true},
	} {
		t.Run(test.name, func(t *testing.T) {
			dir := t.TempDir()
			// Only the vendor report boundary is replaced. The adapter's command,
			// decoding and readiness decision are real production code.
			if err := os.WriteFile(filepath.Join(dir, "lychee"), []byte("#!/bin/sh\ncat <<'REPORT'\n"+test.body+"\nREPORT\n"), 0o700); err != nil {
				t.Fatal(err)
			}
			t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
			if _, err := check(nil, []string{"README.md"}); (err != nil) != test.wantError {
				t.Fatalf("report accepted=%t, want=%t: %v", err == nil, !test.wantError, err)
			}
		})
	}
}

func TestRetryableNetworkReport(t *testing.T) {
	tests := []struct {
		name string
		code int
		text string
		want bool
	}{
		{"Linux reset", 0, "Network error: Network error: Connection reset by peer (os error 104)", true},
		{"other network error", 0, "Network error: invalid peer certificate", false},
		{"HTTP denial", 403, "Network error: Connection reset by peer (os error 104)", false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			var observation link
			observation.Status.Code = tt.code
			observation.Status.Text = tt.text
			if got := observation.retryable(); got != tt.want {
				t.Fatalf("retryable() = %t, want %t", got, tt.want)
			}
		})
	}
}

func TestMissingValidatorFailsClosed(t *testing.T) {
	t.Setenv("PATH", t.TempDir())
	if _, err := check(nil, []string{"README.md"}); err == nil {
		t.Fatal("unavailable validator was accepted")
	}
}

// Dump mode can return zero while warning that extraction skipped an input.
func TestExtractionWarningFailsClosed(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "lychee"), []byte("#!/bin/sh\nprintf '%s\\n' 'https://example.com/'\nprintf '%s\\n' 'WARN: skipped a broken input' >&2\n"), 0o700); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	if _, err := extract(nil, []string{"README.md"}); err == nil {
		t.Fatal("incomplete extraction was accepted")
	}
}

func TestRetrySuccessMustNameRequestedURL(t *testing.T) {
	for _, target := range []string{"https://example.com/", "https://example.com/different"} {
		t.Run(target, func(t *testing.T) {
			dir := t.TempDir()
			config := filepath.Join(dir, "lychee.toml")
			if err := os.WriteFile(config, []byte("max_retries = 1\n"), 0o600); err != nil {
				t.Fatal(err)
			}
			first := `{"total":1,"unique":1,"successful":0,"errors":1,"unknown":0,"unsupported":0,"timeouts":0,"excludes":0,"error_map":{"links.md":[{"url":"https://example.com/","status":{"text":"503 Service Unavailable","code":503}}]},"success_map":{},"timeout_map":{},"excluded_map":{},"detailed_stats":true}`
			second := `{"total":1,"unique":1,"successful":1,"errors":0,"unknown":0,"unsupported":0,"timeouts":0,"excludes":0,"error_map":{},"success_map":{"links.md":[{"url":"` + target + `","status":{"text":"200 OK","code":200}}]},"timeout_map":{},"excluded_map":{},"detailed_stats":true}`
			marker := filepath.Join(dir, "first-pass")
			script := "#!/bin/sh\ncase \" $* \" in *' --dump '*) printf '%s\\n' 'https://example.com/'; exit 0;; esac\nif [ -f '" + marker + "' ]; then\ncat <<'REPORT'\n" + second + "\nREPORT\nelse\ntouch '" + marker + "'\ncat <<'REPORT'\n" + first + "\nREPORT\nexit 2\nfi\n"
			if err := os.WriteFile(filepath.Join(dir, "lychee"), []byte(script), 0o700); err != nil {
				t.Fatal(err)
			}
			t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
			err := run([]string{"--config", config, "--format", "detailed", "links.md"})
			if (err == nil) != (target == "https://example.com/") {
				t.Fatalf("retry accepted=%t for %s: %v", err == nil, target, err)
			}
		})
	}
}
