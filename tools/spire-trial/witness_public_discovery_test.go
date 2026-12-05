package spiretrial

import (
	"bytes"
	"encoding/json"
	"errors"
	"regexp"
	"slices"
	"testing"
)

const witnessPrimaryDiscoveryURL = "https://127.0.0.1:18543"

// The protected caller obtains the exact issuer from the dedicated bucket's
// managed domain. The fixture accepts only the root of an R2 development URL.
var witnessR2IssuerPattern = regexp.MustCompile(`^https://pub-[0-9a-f]{32}\.r2\.dev$`)

func witnessPublicDiscovery(body []byte, issuer string) (json.RawMessage, error) {
	var document struct {
		Issuer        string   `json:"issuer"`
		JWKS          string   `json:"jwks_uri"`
		Authorization string   `json:"authorization_endpoint"`
		ResponseTypes []string `json:"response_types_supported"`
		SubjectTypes  []string `json:"subject_types_supported"`
		Algorithms    []string `json:"id_token_signing_alg_values_supported"`
	}
	if !witnessR2IssuerPattern.MatchString(issuer) ||
		json.Unmarshal(body, &document) != nil ||
		document.Issuer != issuer || document.JWKS != witnessPrimaryDiscoveryURL+"/keys" || document.Authorization != "" ||
		!slices.Equal(document.ResponseTypes, []string{"id_token"}) ||
		!slices.Equal(document.SubjectTypes, []string{"public"}) ||
		!slices.Equal(document.Algorithms, []string{"RS256", "ES256", "ES384"}) {
		return nil, errors.New("unexpected witness discovery metadata")
	}
	document.JWKS = issuer + "/keys"
	return json.Marshal(document)
}

func TestWitnessPublicDiscoveryUsesOnlyTheBoundIssuerAndKeysURL(t *testing.T) {
	const issuer = "https://pub-0123456789abcdef0123456789abcdef.r2.dev"
	document := map[string]any{
		"issuer": issuer, "jwks_uri": witnessPrimaryDiscoveryURL + "/keys", "authorization_endpoint": "",
		"response_types_supported": []string{"id_token"}, "subject_types_supported": []string{"public"},
		"id_token_signing_alg_values_supported": []string{"RS256", "ES256", "ES384"},
		"local_diagnostics":                     "private fixture metadata",
	}
	source, err := json.Marshal(document)
	if err != nil {
		t.Fatal(err)
	}
	exported, err := witnessPublicDiscovery(source, issuer)
	if err != nil {
		t.Fatal(err)
	}
	var result map[string]any
	if err := json.Unmarshal(exported, &result); err != nil {
		t.Fatal(err)
	}
	if result["issuer"] != issuer || result["jwks_uri"] != issuer+"/keys" ||
		len(result) != 6 || bytes.Contains(exported, []byte("private fixture metadata")) ||
		bytes.Contains(exported, []byte("127.0.0.1")) {
		t.Fatal("discovery export did not preserve the bound public metadata")
	}
	for _, invalid := range []string{
		"http://pub-0123456789abcdef0123456789abcdef.r2.dev",
		issuer + "/",
		issuer + "?other",
		issuer + ".example.invalid",
		"https://unrelated.r2.dev",
	} {
		if got, err := witnessPublicDiscovery(source, invalid); err == nil || len(got) != 0 {
			t.Fatal("export accepted a different publication origin")
		}
	}
	for field, wrong := range map[string]any{
		"issuer": "https://issuer.example.invalid", "jwks_uri": issuer + "/different",
		"authorization_endpoint": issuer + "/authorize", "response_types_supported": []string{"code"},
		"subject_types_supported": []string{"pairwise"}, "id_token_signing_alg_values_supported": []string{"HS256"},
	} {
		original := document[field]
		document[field] = wrong
		source, err := json.Marshal(document)
		if err != nil {
			t.Fatal(err)
		}
		if got, err := witnessPublicDiscovery(source, issuer); err == nil || len(got) != 0 {
			t.Errorf("export accepted unexpected %s", field)
		}
		document[field] = original
	}
}
