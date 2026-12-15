// These tests run the same lychee executable and configuration as MegaLinter.
// Only the upstream HTTP responses are controlled; no request goes to Godot.
package lycheeretry_test

import (
	"context"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"regexp"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// Losing the additional retry budget must turn a recoverable rate limit into a
// failing link. Accepting 429 or excluding Godot must also fail the request trace.
func TestGodotLinksRecoverAfterRateLimit(t *testing.T) {
	t.Parallel()
	for _, page := range []string{"class_crypto.html", "class_cryptokey.html"} {
		t.Run(page, func(t *testing.T) {
			t.Parallel()
			checkLink(t, page, 429, 4, http.StatusOK, []int{429, 429, 429, 429, 200}, true)
		})
	}
}

// A retry policy must never make a permanently missing page acceptable.
func TestDeadLinkStillFails(t *testing.T) {
	t.Parallel()
	checkLink(t, "missing.html", 404, 0, http.StatusNotFound, []int{404}, false)
}

// A host that never recovers must exhaust the budget and remain a failed link.
func TestPersistentRateLimitStillFails(t *testing.T) {
	t.Parallel()
	checkLink(t, "limited.html", 429, 0, http.StatusTooManyRequests, []int{429, 429, 429, 429, 429, 429}, false)
}

// Temporary server errors must use the retry budget rather than fail after one request.
func TestLinksRecoverAfterServerError(t *testing.T) {
	t.Parallel()
	forEachServerError(t, func(t *testing.T, status int) {
		checkLink(t, fmt.Sprintf("temporary-%d.html", status), status, 2, http.StatusOK, []int{status, status, 200}, true)
	})
}

// Retrying must never turn a permanent server error into a successful link.
func TestPersistentServerErrorStillFails(t *testing.T) {
	t.Parallel()
	forEachServerError(t, func(t *testing.T, status int) {
		checkLink(t, fmt.Sprintf("persistent-%d.html", status), status, 0, status, []int{status, status, status, status, status, status}, false)
	})
}

func forEachServerError(t *testing.T, test func(*testing.T, int)) {
	t.Helper()
	for _, status := range []int{http.StatusInternalServerError, http.StatusBadGateway, http.StatusServiceUnavailable, http.StatusGatewayTimeout} {
		t.Run(fmt.Sprint(status), func(t *testing.T) {
			t.Parallel()
			test(t, status)
		})
	}
}

// A 429 followed by a server error must not start a second retry budget.
func TestRateLimitThenServerErrorSharesBudget(t *testing.T) {
	t.Parallel()
	checkLink(t, "mixed-status.html", 429, 2, 503, []int{429, 429, 503, 503, 503, 503}, false)
}

func TestTransportRetries(t *testing.T) {
	t.Parallel()
	const timeout = 0 // The fixture waits for the client to give up without sending a response.
	const reset = -1
	for _, tc := range []struct {
		name     string
		outcomes []int
		failure  string
	}{
		{"recovered timeout", []int{timeout, http.StatusOK}, ""},
		{"timeout then dead link", []int{timeout, http.StatusNotFound}, "[404]"},
		{"server error then timeout", []int{http.StatusServiceUnavailable, timeout, http.StatusOK}, ""},
		{"shared budget exhausted", []int{timeout, 429, 502, 503, 500, timeout}, "[timeout]"},
		{"recovered reset", []int{reset, http.StatusOK}, ""},
		{"reset then dead link", []int{reset, http.StatusNotFound}, "[404]"},
		{"reset exhausts shared budget", []int{reset, 429, 502, reset, 503, reset}, "[0]"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			var requests atomic.Int32
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				attempt := int(requests.Add(1))
				if attempt > len(tc.outcomes) {
					w.WriteHeader(http.StatusOK)
					return
				}
				status := tc.outcomes[attempt-1]
				switch status {
				case timeout:
					<-r.Context().Done()
				case reset:
					resetConnection(t, w)
				default:
					w.WriteHeader(status)
				}
			}))
			defer server.Close()
			target := server.URL + "/page"
			input := filepath.Join(t.TempDir(), "links.md")
			if err := os.WriteFile(input, []byte("[Documentation]("+target+")\n"), 0o600); err != nil {
				t.Fatal(err)
			}
			ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
			defer cancel()
			cmd := lycheeCommand(t, ctx, "--no-progress", "--timeout", "1", "--", input)
			output, err := cmd.CombinedOutput()
			if got := int(requests.Load()); got != len(tc.outcomes) {
				t.Errorf("observed %d requests, want %d\n%s", got, len(tc.outcomes), output)
			}
			if tc.failure == "" {
				if err != nil || !strings.Contains(string(output), "Errors............0") {
					t.Fatalf("recovered link did not pass: %v\n%s", err, output)
				}
			} else if err == nil || !strings.Contains(string(output), tc.failure+" "+target) {
				t.Fatalf("validator did not report %s for the link: %v\n%s", tc.failure, err, output)
			}
		})
	}
}

func resetConnection(t *testing.T, w http.ResponseWriter) {
	t.Helper()
	conn, _, err := http.NewResponseController(w).Hijack()
	if err != nil {
		t.Errorf("cannot reset fixture connection: %v", err)
		return
	}
	defer conn.Close()
	tcp, ok := conn.(*net.TCPConn)
	if !ok {
		t.Error("connection reset fixture requires a TCP connection")
		return
	}
	if err := tcp.SetLinger(0); err != nil {
		t.Errorf("cannot force fixture connection reset: %v", err)
	}
}

func TestHealthyLinkPassesWithoutRetry(t *testing.T) {
	t.Parallel()
	checkLink(t, "healthy.html", 200, 0, http.StatusOK, []int{200}, true)
}

// Lychee reports game WebSocket examples as unsupported protocols, not dead web pages.
func TestUnsupportedProtocolRetainsNativeResult(t *testing.T) {
	t.Parallel()
	input := filepath.Join(t.TempDir(), "protocol.md")
	if err := os.WriteFile(input, []byte("[Zone connection](wss://127.0.0.1:8443/zone)\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	cmd := lycheeCommand(t, ctx, "--format", "detailed", "--", input)
	output, err := cmd.CombinedOutput()
	if err != nil || !regexp.MustCompile(`Unsupported\.+1`).Match(output) {
		t.Fatalf("native protocol result changed: %v\n%s", err, output)
	}
}

// Flattening and retrying must preserve literal entities in the requested query.
func TestEntitiesInURLAreNotDecodedTwice(t *testing.T) {
	t.Parallel()
	for _, failures := range []int{0, 2} {
		t.Run(fmt.Sprint(failures), func(t *testing.T) {
			t.Parallel()
			var mu sync.Mutex
			var queries []string
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				mu.Lock()
				defer mu.Unlock()
				queries = append(queries, r.URL.RawQuery)
				status := 200
				if len(queries) <= failures {
					status = 503
				}
				w.WriteHeader(status)
			}))
			defer server.Close()
			input := filepath.Join(t.TempDir(), "entity.md")
			// One Markdown parse turns &amp;amp; into the literal URL text &amp;.
			if err := os.WriteFile(input, []byte("[Literal entity](<"+server.URL+"/?first=1&amp;amp;second=2>)\n"), 0o600); err != nil {
				t.Fatal(err)
			}
			ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
			defer cancel()
			cmd := lycheeCommand(t, ctx, "--format", "detailed", "--", input)
			output, err := cmd.CombinedOutput()
			if err != nil {
				t.Fatalf("entity link check failed: %v\n%s", err, output)
			}
			mu.Lock()
			defer mu.Unlock()
			if len(queries) != failures+1 {
				t.Fatalf("requests = %v, want %d", queries, failures+1)
			}
			for _, query := range queries {
				if query != "first=1&amp;second=2" {
					t.Errorf("checked a different query: %q", query)
				}
			}
		})
	}
}

// Duplicate citations share one budget. Both retryable links advance in each
// round while healthy and dead links are never rechecked.
func TestMixedDocumentsRetryOnlyAffectedLinks(t *testing.T) {
	t.Parallel()
	var mu sync.Mutex
	counts := map[string]int{}
	var ranSerially bool
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		defer mu.Unlock()
		counts[r.URL.Path]++
		status := 200
		switch r.URL.Path {
		case "/persistent":
			status = 503
			ranSerially = ranSerially || (counts[r.URL.Path] > 2 && counts["/slow"] < 2)
		case "/slow":
			status = 504
			ranSerially = ranSerially || (counts[r.URL.Path] > 2 && counts["/persistent"] < 2)
		case "/missing":
			status = 404
		}
		w.WriteHeader(status)
	}))
	defer server.Close()
	dir := t.TempDir()
	first, second := filepath.Join(dir, "first.md"), filepath.Join(dir, "second.md")
	if err := os.WriteFile(first, []byte(fmt.Sprintf("[Persistent](%s/persistent)\n[Healthy](%s/healthy)\n[Missing](%s/missing)\n", server.URL, server.URL, server.URL)), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(second, []byte(fmt.Sprintf("[Same persistent page](%s/persistent)\n[Slow](%s/slow)\n", server.URL, server.URL)), 0o600); err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 55*time.Second)
	defer cancel()
	cmd := lycheeCommand(t, ctx, "--format", "detailed", "--no-progress", "--", first, second)
	output, commandErr := cmd.CombinedOutput()
	if ctx.Err() != nil || commandErr == nil {
		t.Fatalf("permanent failures must fail within the deadline: %v\n%s", commandErr, output)
	}
	mu.Lock()
	defer mu.Unlock()
	if !reflect.DeepEqual(counts, map[string]int{"/persistent": 6, "/slow": 6, "/healthy": 1, "/missing": 1}) {
		t.Errorf("requests = %v, want one shared six-request budget and one request per other URL\n%s", counts, output)
	}
	if ranSerially {
		t.Errorf("one URL retried twice before the other entered the first retry round: %v", counts)
	}
	t.Logf("mixed document requests: %v", counts)
}

// checkLink verifies the production policy against a controlled HTTP response
// sequence and requires both the request trace and lychee's exit status to agree.
func checkLink(t *testing.T, page string, retryStatus, transientAttempts, terminalStatus int, wantStatuses []int, wantSuccess bool) {
	t.Helper()
	validator := os.Getenv("LYCHEE_VALIDATOR")
	if validator == "" {
		validator = "lychee"
	}
	lychee, err := exec.LookPath(validator)
	if err != nil {
		t.Fatalf("lychee is required: %v", err)
	}
	root, err := filepath.Abs("../..")
	if err != nil {
		t.Fatal(err)
	}
	config := filepath.Join(root, "lychee.toml")
	if _, err := os.Stat(config); err != nil {
		t.Fatalf("production config is required: %v", err)
	}
	var mu sync.Mutex
	var statuses []int
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		mu.Lock()
		defer mu.Unlock()
		status := terminalStatus
		if len(statuses) < transientAttempts {
			status = retryStatus
		}
		statuses = append(statuses, status)
		w.Header().Set("Content-Type", "text/html")
		w.WriteHeader(status)
	}))
	t.Cleanup(server.Close)
	url := "https://docs.godotengine.org/en/stable/classes/" + page
	input := filepath.Join(t.TempDir(), "links.md")
	if err := os.WriteFile(input, []byte(fmt.Sprintf("[Godot documentation](%s)\n", url)), 0o600); err != nil {
		t.Fatal(err)
	}
	// Remapping happens before exclusions. Prove that the original Godot URL is
	// still checked before remapping it, or a Godot exclusion could pass against
	// localhost while silently removing the real documentation from lint.
	dumpCtx, dumpCancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer dumpCancel()
	dump := exec.CommandContext(dumpCtx, lychee, "--dump", "--config", config, "--", input)
	dump.Dir = root
	links, err := dump.CombinedOutput()
	if err != nil {
		t.Fatalf("extract links with production policy: %v\n%s", err, links)
	}
	if !strings.Contains(string(links), url) {
		t.Fatalf("production policy excluded the Godot URL before any HTTP check: %s\n%s", url, links)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, lychee,
		"--format", "detailed", "--no-progress", "--timeout", "45",
		"--config", config, "--remap", "^"+regexp.QuoteMeta(url)+"$ "+server.URL+"/"+page,
		"--", input)
	cmd.Dir = root
	output, commandErr := cmd.CombinedOutput()
	if ctx.Err() != nil {
		t.Fatalf("link check exceeded its regression deadline: %v\n%s", ctx.Err(), output)
	}
	mu.Lock()
	gotStatuses := append([]int(nil), statuses...)
	mu.Unlock()
	if !reflect.DeepEqual(gotStatuses, wantStatuses) {
		t.Errorf("HTTP responses observed by lychee = %v, want %v\n%s", gotStatuses, wantStatuses, output)
	}
	if (commandErr == nil) != wantSuccess {
		t.Errorf("link check success = %t, want %t (error: %v)\n%s", commandErr == nil, wantSuccess, commandErr, output)
	}
	if !wantSuccess && !strings.Contains(string(output), fmt.Sprintf("[%d]", wantStatuses[len(wantStatuses)-1])) {
		t.Errorf("link failed without the expected HTTP status; another error cannot satisfy this test:\n%s", output)
	}
	t.Logf("%s: HTTP responses %v; lychee success=%t", page, gotStatuses, commandErr == nil)
}

// lycheeCommand selects the real validator and production configuration while
// callers own deadlines, input files and native result assertions.
func lycheeCommand(t *testing.T, ctx context.Context, args ...string) *exec.Cmd {
	t.Helper()
	validator := os.Getenv("LYCHEE_VALIDATOR")
	if validator == "" {
		validator = "lychee"
	}
	root, err := filepath.Abs("../..")
	if err != nil {
		t.Fatal(err)
	}
	options := append([]string{"--config", filepath.Join(root, "lychee.toml")}, args...)
	cmd := exec.CommandContext(ctx, validator, options...)
	cmd.Dir = root
	return cmd
}
