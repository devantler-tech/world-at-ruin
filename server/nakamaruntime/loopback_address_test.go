package nakamaruntime

import (
	"net"
	"os"
	"strconv"
	"sync/atomic"
	"testing"
)

// Systems hand out their temporary ports from 32768 (Linux) or 49152 (macOS)
// and up. A port below that is never given to somebody who asks for any port.
const (
	firstFixturePort = 20000
	fixturePorts     = 32768 - firstFixturePort
)

// fixturePort starts at a place of its own in every test process.
var fixturePort atomic.Int64

func init() { fixturePort.Store(int64(os.Getpid()) % fixturePorts * 7) }

// loopbackAddress returns an address that stays free until the code under test
// binds it. A port the system chose may be given away again in between.
func loopbackAddress(t *testing.T) string {
	t.Helper()
	for range 100 {
		port := firstFixturePort + fixturePort.Add(1)%fixturePorts
		address := net.JoinHostPort("127.0.0.1", strconv.FormatInt(port, 10))
		probe, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp", address)
		if err != nil {
			continue
		}
		if err := probe.Close(); err != nil {
			t.Fatal(err)
		}
		return address
	}
	t.Fatal("no free loopback address for the fixture")
	return ""
}
