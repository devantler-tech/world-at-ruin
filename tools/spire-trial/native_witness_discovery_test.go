//go:build war_spire_trial && linux

package spiretrial

import (
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"testing"
)

var witnessR2Issuer = flag.String("war-witness-r2-issuer", "", "issuer for an explicit public witness artifact")

func TestNativeSPIREWitnessDiscovery(t *testing.T) {
	const (
		primaryURL   = "https://127.0.0.1:18543"
		alternateURL = "https://127.0.0.1:18544"
	)
	issuer := primaryURL
	if *witnessR2Issuer != "" {
		if !witnessR2IssuerPattern.MatchString(*witnessR2Issuer) {
			t.Fatal("invalid public witness issuer")
		}
		issuer = *witnessR2Issuer
	}
	fixture := newControllerFixture(t)
	primary := fixture.startJWTIssuer("witness-primary", 18443, issuer)
	alternate := fixture.startJWTIssuer("witness-alternate", 18444, issuer)
	discovery := newWitnessDiscovery(fixture)
	primaryProvider := discovery.start("primary", primary, primaryURL, issuer)
	alternateProvider := discovery.start("alternate", alternate, alternateURL, issuer)
	primaryKeys, primaryMetadata := discovery.fetch("primary", primaryURL, issuer)
	alternateKeys, _ := discovery.fetch("alternate", alternateURL, issuer)

	custodian := fixture.startWorker("custodian", primary)
	alternateCustodian := fixture.startWorker("custodian", alternate)
	supervisor := fixture.startWorker("supervisor", primary)
	examine := func(worker *nativeWorker, keys, credential string) response {
		return worker.exchange(command{
			Op: "witness-jwt", Server: issuer, TrustBundle: keys, Credential: credential,
		})
	}

	var export []byte
	if !t.Failed() && *witnessR2Issuer != "" {
		metadata, err := witnessPublicDiscovery(primaryMetadata, primaryURL+"/keys", issuer)
		if err != nil {
			t.Fatal(err)
		}
		jwks, err := os.ReadFile(primaryKeys)
		if err != nil {
			t.Fatal(err)
		}
		// These are the exact public key bytes used by the positive and refusal
		// controls. No JWT or private signing material is part of the artifact.
		export, err = json.Marshal(struct {
			Discovery json.RawMessage `json:"discovery"`
			JWKS      json.RawMessage `json:"jwks"`
		}{metadata, jwks})
		if err != nil {
			t.Fatal(err)
		}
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
	if t.Failed() {
		return
	}
	if len(export) > 0 {
		fmt.Printf("SPIRE WITNESS PUBLIC %s\n", export)
	}

	fmt.Println("SPIRE WITNESS NATIVE PASS: witness HTTPS discovery, exact custodian JWT, wrong issuer signer, workload and audience refusals, and owned cleanup")
}
