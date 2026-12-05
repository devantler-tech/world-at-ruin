package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"regexp"
	"strings"
	"time"

	jose "github.com/go-jose/go-jose/v4"
	"github.com/go-jose/go-jose/v4/jwt"
)

const (
	issuer       = "https://token.actions.githubusercontent.com"
	audience     = "urn:devantler-tech:world-at-ruin:custody-witness-preflight"
	repository   = "devantler-tech/world-at-ruin"
	repositoryID = "1303188705"
	ownerID      = "178524219"
	maintainer   = "devantler"
	maintainerID = "26203420"
	mainRef      = "refs/heads/main"
	subject      = "repo:devantler-tech@" + ownerID + "/world-at-ruin@" + repositoryID + ":ref:" + mainRef
	callerRef    = repository + "/.github/workflows/custody-witness-trial.yaml@" + mainRef
	reusableRef  = repository + "/.github/workflows/custody-witness-trial-job.yaml@" + mainRef
	maxBodyBytes = 128 << 10
)

var (
	sourcePattern = regexp.MustCompile(`^[a-f0-9]{40}$`)
	runIDPattern  = regexp.MustCompile(`^[1-9][0-9]{0,20}$`)
)

type workflowClaims struct {
	Repository     string `json:"repository"`
	RepositoryID   string `json:"repository_id"`
	OwnerID        string `json:"repository_owner_id"`
	Actor          string `json:"actor"`
	ActorID        string `json:"actor_id"`
	Ref            string `json:"ref"`
	SourceSHA      string `json:"sha"`
	WorkflowRef    string `json:"workflow_ref"`
	WorkflowSHA    string `json:"workflow_sha"`
	JobWorkflowRef string `json:"job_workflow_ref"`
	JobWorkflowSHA string `json:"job_workflow_sha"`
	Event          string `json:"event_name"`
	RunID          string `json:"run_id"`
	RunAttempt     string `json:"run_attempt"`
	Runner         string `json:"runner_environment"`
}

func main() {
	if err := proveIdentity(); err != nil {
		fmt.Fprintln(os.Stderr, "WITNESS_GITHUB_IDENTITY=UNVERIFIED", err)
		os.Exit(1)
	}

	fmt.Println("WITNESS_GITHUB_IDENTITY=VERIFIED")
}

func proveIdentity() error {
	source, runID := os.Getenv("GITHUB_SHA"), os.Getenv("GITHUB_RUN_ID")
	if !sourcePattern.MatchString(source) || !runIDPattern.MatchString(runID) {
		return errors.New("invalid execution binding")
	}

	endpoint, err := tokenRequestURL(os.Getenv("ACTIONS_ID_TOKEN_REQUEST_URL"))
	bearer := os.Getenv("ACTIONS_ID_TOKEN_REQUEST_TOKEN")
	if err != nil || bearer == "" {
		return errors.New("missing or invalid GitHub token request")
	}

	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()

	client := &http.Client{
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}

	var response struct {
		Value string `json:"value"`
	}
	if !getJSON(ctx, client, endpoint.String(), bearer, &response) || response.Value == "" {
		return errors.New("GitHub token request failed")
	}

	var keys jose.JSONWebKeySet
	if !getJSON(ctx, client, issuer+"/.well-known/jwks", "", &keys) {
		return errors.New("GitHub signing key request failed")
	}

	return validateToken(response.Value, keys, source, runID, time.Now())
}

func validateToken(compact string, keys jose.JSONWebKeySet, source, runID string, now time.Time) error {
	token, err := jwt.ParseSigned(compact, []jose.SignatureAlgorithm{jose.RS256})
	if err != nil || len(token.Headers) != 1 || token.Headers[0].KeyID == "" {
		return errors.New("invalid GitHub token envelope")
	}

	matches := keys.Key(token.Headers[0].KeyID)
	if len(matches) != 1 {
		return errors.New("GitHub signing key is not unique")
	}

	var standard jwt.Claims
	var workflow workflowClaims
	if err = token.Claims(matches[0].Key, &standard, &workflow); err != nil {
		return errors.New("GitHub token signature or claims invalid")
	}

	if standard.Expiry == nil || standard.NotBefore == nil || standard.IssuedAt == nil ||
		len(standard.Audience) != 1 || standard.Audience[0] != audience {
		return errors.New("GitHub token time or audience claims invalid")
	}

	expected := jwt.Expected{Issuer: issuer, Subject: subject, Time: now}
	if err = standard.ValidateWithLeeway(expected, 15*time.Second); err != nil {
		return errors.New("GitHub token issuer, subject or lifetime mismatch")
	}

	identity := workflowClaims{
		Repository: repository, RepositoryID: repositoryID, OwnerID: ownerID,
		Actor: maintainer, ActorID: maintainerID,
		Ref: mainRef, WorkflowRef: callerRef, JobWorkflowRef: reusableRef,
		WorkflowSHA: source, JobWorkflowSHA: source, SourceSHA: source,
		RunID: runID, RunAttempt: "1", Event: "workflow_dispatch", Runner: "github-hosted",
	}
	if workflow != identity {
		return errors.New("GitHub workflow execution claims mismatch")
	}

	return nil
}

func getJSON(ctx context.Context, client *http.Client, endpoint, bearer string, target any) bool {
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return false
	}

	request.Header.Set("Accept", "application/json")
	if bearer != "" {
		request.Header.Set("Authorization", "Bearer "+bearer)
	}

	response, err := client.Do(request)
	if err != nil {
		return false
	}
	defer response.Body.Close()

	if response.StatusCode != http.StatusOK {
		return false
	}

	data, err := io.ReadAll(io.LimitReader(response.Body, maxBodyBytes+1))

	return err == nil && len(data) <= maxBodyBytes && json.Unmarshal(data, target) == nil
}

func tokenRequestURL(raw string) (*url.URL, error) {
	endpoint, err := url.Parse(raw)
	if err != nil || endpoint.Scheme != "https" || endpoint.User != nil ||
		endpoint.Host != endpoint.Hostname() || endpoint.Fragment != "" ||
		!strings.HasSuffix(endpoint.Hostname(), ".actions.githubusercontent.com") {
		return nil, errors.New("invalid GitHub token endpoint")
	}

	query, err := url.ParseQuery(endpoint.RawQuery)
	if err != nil || query.Has("audience") {
		return nil, errors.New("invalid GitHub token request audience")
	}

	query.Set("audience", audience)
	endpoint.RawQuery = query.Encode()

	return endpoint, nil
}
