package main

import (
	"crypto/rand"
	"crypto/rsa"
	"strings"
	"testing"
	"time"

	jose "github.com/go-jose/go-jose/v4"
	"github.com/go-jose/go-jose/v4/jwt"
)

func TestMatchingWorkflowIdentityRequiresTrustedSignatureAndExactClaims(t *testing.T) {
	now := time.Unix(1789000000, 0)
	source := strings.Repeat("a", 40)
	runID := "123456789"
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}

	otherKey, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}

	keys := jose.JSONWebKeySet{Keys: []jose.JSONWebKey{
		{Key: &key.PublicKey, KeyID: "test-key", Algorithm: string(jose.RS256), Use: "sig"},
	}}

	tests := []struct {
		name    string
		change  func(*jwt.Claims, *workflowClaims)
		signer  *rsa.PrivateKey
		actorID string
	}{
		{name: "signed matching run", signer: key},
		{
			name: "untrusted signature", signer: otherKey,
		},
		{
			name: "wrong issuer", signer: key,
			change: func(standard *jwt.Claims, _ *workflowClaims) { standard.Issuer = "https://issuer.example" },
		},
		{
			name: "legacy mutable subject", signer: key,
			change: func(standard *jwt.Claims, _ *workflowClaims) {
				standard.Subject = "repo:" + repository + ":ref:" + mainRef
			},
		},
		{
			name: "extra audience", signer: key,
			change: func(standard *jwt.Claims, _ *workflowClaims) {
				standard.Audience = append(standard.Audience, "unexpected")
			},
		},
		{
			name: "expired token", signer: key,
			change: func(standard *jwt.Claims, _ *workflowClaims) {
				standard.Expiry = jwt.NewNumericDate(now.Add(-time.Minute))
			},
		},
		{
			name: "wrong branch", signer: key,
			change: func(_ *jwt.Claims, workflow *workflowClaims) { workflow.Ref = "refs/heads/another" },
		},
		{
			name: "wrong repository ID", signer: key,
			change: func(_ *jwt.Claims, workflow *workflowClaims) { workflow.RepositoryID = "7" },
		},
		{
			name: "wrong maintainer ID", signer: key, actorID: "8",
		},
		{
			name: "wrong reusable workflow", signer: key,
			change: func(_ *jwt.Claims, workflow *workflowClaims) { workflow.JobWorkflowRef = callerRef },
		},
		{
			name: "different reusable workflow commit", signer: key,
			change: func(_ *jwt.Claims, workflow *workflowClaims) {
				workflow.JobWorkflowSHA = strings.Repeat("b", 40)
			},
		},
		{
			name: "different run", signer: key,
			change: func(_ *jwt.Claims, workflow *workflowClaims) { workflow.RunID = "9" },
		},
		{
			name: "rerun", signer: key,
			change: func(_ *jwt.Claims, workflow *workflowClaims) { workflow.RunAttempt = "2" },
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			standard := jwt.Claims{
				Issuer: issuer, Subject: subject, Audience: jwt.Audience{audience},
				IssuedAt:  jwt.NewNumericDate(now.Add(-time.Second)),
				NotBefore: jwt.NewNumericDate(now.Add(-time.Second)),
				Expiry:    jwt.NewNumericDate(now.Add(time.Minute)),
			}
			workflow := workflowClaims{
				Repository: repository, RepositoryID: repositoryID, OwnerID: ownerID,
				Ref: mainRef, WorkflowRef: callerRef, JobWorkflowRef: reusableRef,
				WorkflowSHA: source, JobWorkflowSHA: source, SourceSHA: source,
				RunID: runID, RunAttempt: "1", Event: "workflow_dispatch", Runner: "github-hosted",
			}
			if tt.change != nil {
				tt.change(&standard, &workflow)
			}

			opts := (&jose.SignerOptions{}).WithHeader(jose.HeaderKey("kid"), "test-key")
			signer, err := jose.NewSigner(jose.SigningKey{Algorithm: jose.RS256, Key: tt.signer}, opts)
			if err != nil {
				t.Fatal(err)
			}
			actorID := "26203420"
			if tt.actorID != "" {
				actorID = tt.actorID
			}
			actor := map[string]any{"actor": "devantler", "actor_id": actorID}
			token, err := jwt.Signed(signer).Claims(standard).Claims(workflow).Claims(actor).Serialize()
			if err != nil {
				t.Fatal(err)
			}

			if got, want := validateToken(token, keys, source, runID, now) == nil,
				tt.change == nil && tt.signer == key && tt.actorID == ""; got != want {
				t.Fatalf("accepted = %v, want %v", got, want)
			}
		})
	}
}

func TestRequestURLAcceptsOnlyGitHubActionsHTTPS(t *testing.T) {
	for _, test := range []struct {
		raw  string
		want bool
	}{
		{"https://pipelines.actions.githubusercontent.com/_apis/idtoken?api-version=2.0", true},
		{"https://pipelines.actions.githubusercontent.com/_apis/idtoken?audience=wrong", false},
		{"http://pipelines.actions.githubusercontent.com/_apis/idtoken", false},
		{"https://github.com@outside.example/_apis/idtoken", false},
		{"https://pipelines.actions.githubusercontent.com.outside.example/_apis/idtoken", false},
		{"https://pipelines.actions.githubusercontent.com:8443/_apis/idtoken", false},
	} {
		url, err := tokenRequestURL(test.raw)
		if got := err == nil; got != test.want {
			t.Errorf("%s: accepted = %v, want %v", test.raw, got, test.want)
		}
		if err == nil && url.Query().Get("audience") != audience {
			t.Errorf("%s: request did not bind the probe audience", test.raw)
		}
	}
}
