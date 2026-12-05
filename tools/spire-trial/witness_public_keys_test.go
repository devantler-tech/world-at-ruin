package spiretrial

import (
	"bytes"
	"crypto"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/rsa"
	"encoding/json"
	"errors"
	"testing"

	"github.com/spiffe/go-spiffe/v2/bundle/jwtbundle"
	"github.com/spiffe/go-spiffe/v2/spiffeid"
)

var witnessTrustDomain = spiffeid.RequireTrustDomainFromString("war-fixture.test")

// Re-encode only the verified public key set, so unrelated fields in the
// discovery response never cross the fixture's publication boundary.
func witnessPublicKeys(body []byte) ([]byte, error) {
	var envelope struct {
		Keys []json.RawMessage `json:"keys"`
	}
	if err := json.Unmarshal(body, &envelope); err != nil || len(envelope.Keys) == 0 || len(envelope.Keys) > 100 {
		return nil, errors.New("invalid witness verification key set")
	}
	bundle, err := jwtbundle.Parse(witnessTrustDomain, body)
	if err != nil {
		return nil, errors.New("invalid witness verification key")
	}
	keys := bundle.JWTAuthorities()
	if len(keys) != len(envelope.Keys) {
		return nil, errors.New("duplicate witness verification key IDs")
	}
	for _, key := range keys {
		switch key.(type) {
		case *ecdsa.PublicKey, *rsa.PublicKey:
		default:
			return nil, errors.New("witness export requires public signing keys")
		}
	}
	return bundle.Marshal()
}

func TestWitnessExportRequiresPublicVerificationKeys(t *testing.T) {
	private, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	for _, control := range []struct {
		name   string
		key    crypto.PublicKey
		public bool
	}{
		{name: "public verification key", key: &private.PublicKey, public: true},
		{name: "private signing key", key: private},
		{name: "symmetric key", key: []byte("synthetic-control")},
	} {
		t.Run(control.name, func(t *testing.T) {
			original := jwtbundle.FromJWTAuthorities(witnessTrustDomain, map[string]crypto.PublicKey{"fixture-key": control.key})
			body, err := original.Marshal()
			if err != nil {
				t.Fatal(err)
			}
			body = append([]byte(`{"diagnostic":"foreign metadata",`), body[1:]...)
			exported, err := witnessPublicKeys(body)
			if (err == nil) != control.public {
				t.Fatalf("public export accepted = %v, want %v", err == nil, control.public)
			}
			if !control.public {
				if len(exported) != 0 {
					t.Fatal("refusal returned export data")
				}
				return
			}
			converted, err := jwtbundle.Parse(witnessTrustDomain, exported)
			if err != nil || !converted.Equal(original) || bytes.Contains(exported, []byte("foreign metadata")) {
				t.Fatal("export changed the verification key or copied foreign metadata")
			}
		})
	}
}

func TestWitnessExportRequiresNonemptyUniqueKeyIDs(t *testing.T) {
	private, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	bundle := jwtbundle.FromJWTAuthorities(witnessTrustDomain, map[string]crypto.PublicKey{"fixture-key": &private.PublicKey})
	body, err := bundle.Marshal()
	if err != nil {
		t.Fatal(err)
	}
	var envelope struct{ Keys []json.RawMessage }
	if err := json.Unmarshal(body, &envelope); err != nil || len(envelope.Keys) != 1 {
		t.Fatal("cannot read the generated public key")
	}
	duplicate := []byte(`{"keys":[` + string(envelope.Keys[0]) + "," + string(envelope.Keys[0]) + "]}")
	for _, invalid := range [][]byte{[]byte(`{"keys":[]}`), duplicate} {
		if got, err := witnessPublicKeys(invalid); err == nil || len(got) != 0 {
			t.Fatal("published an empty or ambiguous key set")
		}
	}
}
