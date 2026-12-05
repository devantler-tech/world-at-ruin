//go:build war_spire_trial && linux

package spiretrial

import (
	"context"
	"time"

	"github.com/spiffe/go-spiffe/v2/bundle/jwtbundle"
	"github.com/spiffe/go-spiffe/v2/svid/jwtsvid"
	"github.com/spiffe/go-spiffe/v2/workloadapi"
)

const witnessAudience = "urn:world-at-ruin:custody-witness-fixture"

// Keep issuance and verification inside the process that owns the workload UID.
func verifyWitnessJWT(client *workloadapi.Client, role string, c command) response {
	audience := witnessAudience
	switch c.Credential {
	case "":
	case "wrong-audience":
		audience += ":alternate"
	default:
		return response{Code: "JWTControl", Error: "unknown witness control"}
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	identity := roleID(role)
	issued, err := client.FetchJWTSVID(ctx, jwtsvid.Params{Audience: audience})
	if err != nil || issued.ID != identity {
		return response{Code: "JWTIssuance", Error: "workload API did not issue the attested identity"}
	}
	bundle, err := jwtbundle.Load(identity.TrustDomain(), c.TrustBundle)
	if err != nil {
		return response{Code: "JWTBundle", Error: "discovery keys could not be loaded"}
	}
	verified, err := jwtsvid.ParseAndValidate(issued.Marshal(), bundle, []string{witnessAudience})
	if err != nil {
		return response{Code: "JWTVerification", Error: "discovery keys or audience refused the JWT-SVID"}
	}
	if verified.Claims["iss"] != c.Server || len(verified.Audience) != 1 || verified.Audience[0] != witnessAudience {
		return response{Code: "JWTClaims", Error: "JWT-SVID issuer or audience did not match exactly"}
	}
	if verified.ID != roleID("custodian") {
		return response{Code: "JWTPrincipal", Error: "JWT-SVID is not the custody witness"}
	}
	return response{Verified: true}
}
