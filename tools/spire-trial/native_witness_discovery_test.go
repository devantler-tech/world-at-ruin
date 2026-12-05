//go:build war_spire_trial && linux

package spiretrial

import (
	"fmt"
	"os"
	"testing"
)

func TestNativeSPIREWitnessDiscovery(t *testing.T) {
	fixture := newControllerFixture(t)
	const (
		primaryURL   = "https://127.0.0.1:18543"
		alternateURL = "https://127.0.0.1:18544"
	)
	primary := fixture.startJWTIssuer("witness-primary", 18443, primaryURL)
	alternate := fixture.startJWTIssuer("witness-alternate", 18444, primaryURL)
	discovery := newWitnessDiscovery(fixture)
	primaryProvider := discovery.start("primary", primary, primaryURL, primaryURL)
	alternateProvider := discovery.start("alternate", alternate, alternateURL, primaryURL)
	primaryKeys := discovery.fetch("primary", primaryURL, primaryURL)
	alternateKeys := discovery.fetch("alternate", alternateURL, primaryURL)

	custodian := fixture.startWorker("custodian", primary)
	alternateCustodian := fixture.startWorker("custodian", alternate)
	supervisor := fixture.startWorker("supervisor", primary)
	examine := func(worker *nativeWorker, keys, credential string) response {
		return worker.exchange(command{
			Op: "witness-jwt", Server: primaryURL, TrustBundle: keys, Credential: credential,
		})
	}

	for _, control := range []struct {
		name       string
		worker     *nativeWorker
		keys       string
		credential string
		refusal    string
	}{
		{name: "custodian and primary keys", worker: custodian, keys: primaryKeys},
		{name: "alternate custodian and alternate keys", worker: alternateCustodian, keys: alternateKeys},
		{
			name:   "same custodian and issuer spelling with an untrusted signer",
			worker: alternateCustodian, keys: primaryKeys, refusal: "JWTVerification",
		},
		{name: "wrong workload", worker: supervisor, keys: primaryKeys, refusal: "JWTPrincipal"},
		{
			name: "wrong audience", worker: custodian, keys: primaryKeys,
			credential: "wrong-audience", refusal: "JWTVerification",
		},
	} {
		t.Run(control.name, func(t *testing.T) {
			got := examine(control.worker, control.keys, control.credential)
			if got.Verified != (control.refusal == "") || got.Code != control.refusal {
				t.Fatalf("verified = %v, code = %q, want refusal %q", got.Verified, got.Code, control.refusal)
			}
		})
	}

	fixture.stop(primaryProvider)
	fixture.stop(alternateProvider)
	discovery.requireRetired(primaryURL)
	discovery.requireRetired(alternateURL)
	fixture.close()
	if _, err := os.Stat(fixture.dir); !os.IsNotExist(err) {
		t.Fatal("private witness state survived owned retirement")
	}

	fmt.Println("SPIRE WITNESS NATIVE PASS: witness HTTPS discovery, exact custodian JWT, wrong issuer signer, workload and audience refusals, and owned cleanup")
}
