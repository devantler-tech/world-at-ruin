// The scanner still reports all copies. This boundary accepts only the reviewed
// multiset, not a percentage budget or a baseline silently refreshed by a PR.
package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"
	"unicode/utf8"
)

const adoptionRevision = "4aac026bd2f45e8c6af59238c8fc55bb9238850e"
const scannerVersion = "jscpd 5.4.2"
const cleanupOwner = 276

// A frozen reference is a historical copy kept byte-for-byte as a compatibility
// oracle. Its text can never be shared, so editing the live file it was copied
// from splits clones into new fragments without adding any duplicated text.
const frozenReferencePrefix = "client/tests/historical/"
const frozenReferenceReason = "Frozen version-4 save-reader reference; changing it would erase the historical compatibility oracle."

// cutToken is the one lexical token the scanner reports both fragments of a
// cut sharing: a word, a number or one punctuation character. Anything else in
// a coverage excess is copied text, not a cut.
var cutToken = regexp.MustCompile(`^(?:[A-Za-z_][A-Za-z0-9_]{0,63}|[0-9]{1,64}|[^A-Za-z0-9_\s])$`)

// Go repeats a requirement in every module that needs it, so go.mod lines cannot
// be shared the way code can. moduleVersion and moduleToolchain match the parts of
// a line that an update moves; moduleSyntax is a line that names no dependency.
var (
	moduleVersion   = regexp.MustCompile(`\sv[0-9]+\.[0-9]+\.[0-9]+\S*`)
	moduleToolchain = regexp.MustCompile(`^(go|toolchain)\s+\S+$`)
	moduleSyntax    = regexp.MustCompile(`^(?:|[()]|[a-z]+ \()$`)
	// Go writes this comment itself on a requirement that only other modules need.
	moduleIndirect = regexp.MustCompile(`\s//\s*indirect\s*(?:;.*)?$`)
)

// Hash of the catalog measured by jscpd 5.4.2 on the exact protected adoption
// tree. Later bases must compare against their checked-in catalog.
const adoptionCatalogSHA = "ed84e8493f2f6f70471879a8957bed5988f118e31a4efb296b93ff4f8510ae63"

//go:embed formats.json
var formatData []byte

type location struct {
	Name     string `json:"name"`
	Start    int    `json:"start"`
	End      int    `json:"end"`
	StartLoc *point `json:"startLoc"`
	EndLoc   *point `json:"endLoc"`
}

// point is the scanner's line and column of one end of a clone side.
type point struct {
	Line   *int `json:"line"`
	Column *int `json:"column"`
}

// before reports whether a lies at or before b; a missing coordinate never does.
func (a *point) before(b *point) bool {
	if a == nil || b == nil || a.Line == nil || a.Column == nil || b.Line == nil || b.Column == nil {
		return false
	}
	return *a.Line < *b.Line || (*a.Line == *b.Line && *a.Column <= *b.Column)
}

// revisionPattern is a full commit name, the only base the frozen-reference proof reads.
var revisionPattern = regexp.MustCompile(`^[0-9a-f]{40}$`)

// pair names the language and file pair a clone joins, whatever its text.
type pair struct {
	Format string
	Files  [2]string
}

type clone struct {
	Format   string   `json:"format"`
	Fragment string   `json:"fragment"`
	First    location `json:"firstFile"`
	Second   location `json:"secondFile"`
	Lines    int      `json:"lines"`
	Tokens   int      `json:"tokens"`
}

type statistics struct {
	Clones           *int `json:"clones"`
	Sources          *int `json:"sources"`
	Lines            *int `json:"lines"`
	Tokens           *int `json:"tokens"`
	DuplicatedLines  *int `json:"duplicatedLines"`
	DuplicatedTokens *int `json:"duplicatedTokens"`
}

type report struct {
	Duplicates *[]clone `json:"duplicates"`
	Statistics *struct {
		DetectionDate string                `json:"detectionDate"`
		Total         statistics            `json:"total"`
		Formats       map[string]statistics `json:"formats"`
	} `json:"statistics"`
}

type entry struct {
	Key          string    `json:"identitySHA256"`
	Format       string    `json:"format"`
	Files        [2]string `json:"files"`
	FragmentSHA  string    `json:"fragmentSHA256"`
	Occurrences  int       `json:"occurrences"`
	CleanupIssue int       `json:"cleanupIssue,omitempty"`
	Reason       string    `json:"reason,omitempty"`
}

type catalog struct {
	Schema           int     `json:"schema"`
	AdoptionRevision string  `json:"adoptionRevision"`
	Scanner          string  `json:"scanner"`
	SettingsSHA      string  `json:"settingsSHA256"`
	Entries          []entry `json:"entries"`
}

// main dispatches bounded scanning, catalog generation or acceptance checking.
func main() {
	var err error
	args := os.Args[1:]
	switch {
	case len(args) == 4 && args[0] == "generate":
		err = generate(args[1], args[2], args[3])
	case len(args) == 4 && args[0] == "scan":
		err = scan(args[1], args[2], args[3])
	case len(args) == 8 && args[0] == "check":
		err = check(args[1], args[2], args[3], args[4], args[5], args[6], args[7])
	default:
		err = fmt.Errorf("usage: duplication-guard scan SCANNER OUTPUT CONFIG | generate REPORT CONFIG CATALOG | check REPORT CATALOG BASE-CATALOG CONFIG OWNER BASE-REVISION BASE-REPORT")
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "DUPLICATION FAIL:", err)
		os.Exit(1)
	}
}

// decode reads exactly one JSON value, optionally rejecting unknown fields.
func decode(path string, value any, strict bool) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	decoder := json.NewDecoder(bytes.NewReader(data))
	if strict {
		decoder.DisallowUnknownFields()
	}
	if err = decoder.Decode(value); err != nil {
		return err
	}
	if decoder.Decode(new(any)) != io.EOF {
		return fmt.Errorf("trailing JSON")
	}
	return nil
}

// digest returns the hexadecimal SHA-256 used to bind policy and clone identity.
func digest(value []byte) string {
	sum := sha256.Sum256(value)
	return hex.EncodeToString(sum[:])
}

// settings binds detection configuration, arguments and the source inventory.
func settings(path string) (string, error) {
	var config map[string]any
	if err := decode(path, &config, false); err != nil {
		return "", fmt.Errorf("settings: %w", err)
	}
	if config == nil {
		return "", fmt.Errorf("settings are missing")
	}
	data, err := json.Marshal(struct {
		Config          map[string]any `json:"config"`
		Arguments       []string       `json:"arguments"`
		SourceSelection string         `json:"sourceSelection"`
		FormatsSHA      string         `json:"formatsSHA256"`
	}{Config: config, Arguments: []string{"--no-gitignore"}, SourceSelection: "tracked-readable-unsuppressed-v2", FormatsSHA: digest(formatData)})
	return digest(data), err
}

// statsValues requires present, nonnegative counters and plausible source totals.
func statsValues(s statistics) ([]int, error) {
	var result []int
	for _, value := range []*int{s.Clones, s.Sources, s.Lines, s.Tokens, s.DuplicatedLines, s.DuplicatedTokens} {
		if value == nil || *value < 0 {
			return nil, fmt.Errorf("missing or negative statistics")
		}
		result = append(result, *value)
	}
	if result[1] == 0 || result[2] == 0 || result[3] == 0 || result[4] > result[2] || result[5] > result[3] {
		return nil, fmt.Errorf("empty or inconsistent source statistics")
	}
	return result, nil
}

// readReport validates clone locations and reconciles format and total counters.
func readReport(path string) (report, error) {
	var value report
	if err := decode(path, &value, false); err != nil {
		return value, fmt.Errorf("report: %w", err)
	}
	if value.Duplicates == nil || value.Statistics == nil || len(value.Statistics.Formats) == 0 {
		return value, fmt.Errorf("missing report statistics or duplicates")
	}
	if _, err := time.Parse(time.RFC3339Nano, value.Statistics.DetectionDate); err != nil {
		return value, fmt.Errorf("missing detection timestamp")
	}
	total, err := statsValues(value.Statistics.Total)
	if err != nil {
		return value, err
	}
	var sums [6]int
	byFormat := make(map[string]int)
	for _, copy := range *value.Duplicates {
		if copy.Format == "" || strings.TrimSpace(copy.Fragment) == "" || copy.Lines < 1 || copy.Tokens < 1 {
			return value, fmt.Errorf("incomplete clone")
		}
		for _, where := range []location{copy.First, copy.Second} {
			if where.Name == "" || filepath.IsAbs(where.Name) || filepath.ToSlash(filepath.Clean(where.Name)) != where.Name || strings.HasPrefix(where.Name, "../") || where.Start < 1 || where.End < where.Start {
				return value, fmt.Errorf("invalid clone location")
			}
		}
		byFormat[copy.Format]++
	}
	for format, stats := range value.Statistics.Formats {
		values, err := statsValues(stats)
		if err != nil {
			return value, err
		}
		if values[0] != byFormat[format] {
			return value, fmt.Errorf("inconsistent format statistics")
		}
		delete(byFormat, format)
		for i, v := range values {
			sums[i] += v
		}
	}
	if len(byFormat) != 0 || total[0] != len(*value.Duplicates) {
		return value, fmt.Errorf("inconsistent clone statistics")
	}
	for i, v := range sums {
		if v != total[i] {
			return value, fmt.Errorf("inconsistent total statistics")
		}
	}
	return value, nil
}

// identity names a clone by language, file pair and content rather than line offset.
func identity(copy clone) entry {
	files := [2]string{copy.First.Name, copy.Second.Name}
	if files[1] < files[0] {
		files[0], files[1] = files[1], files[0]
	}
	e := entry{Format: copy.Format, Files: files, FragmentSHA: digest([]byte(copy.Fragment)), Occurrences: 1}
	key, _ := json.Marshal([]string{e.Format, e.Files[0], e.Files[1], e.FragmentSHA})
	e.Key = digest(key)
	return e
}

// generate proposes current occurrences while preserving retained review annotations.
func generate(reportPath, configPath, catalogPath string) error {
	r, err := readReport(reportPath)
	if err != nil {
		return err
	}
	sha, err := settings(configPath)
	if err != nil {
		return err
	}
	_, previous, err := readCatalog(catalogPath)
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return fmt.Errorf("existing catalog annotations: %w", err)
	}
	// A catalog that loaded, even with no entries, makes this an update.
	update := err == nil
	entries := make(map[string]entry)
	for _, copy := range *r.Duplicates {
		e := identity(copy)
		if modulePair(e) {
			// check judges these against the base files, never by a catalog entry.
			continue
		}
		if _, known := previous[e.Key]; !known && update && frozenPair(e.Files) {
			// A split of an existing frozen-reference clone is accepted by
			// check's base proof, never by a new catalog entry.
			continue
		}
		if existing, ok := entries[e.Key]; ok {
			e.Occurrences = existing.Occurrences + 1
		}
		e.CleanupIssue = cleanupOwner
		if frozenPair(e.Files) {
			e.CleanupIssue = 0
			e.Reason = frozenReferenceReason
		} else if e.Format == "csv" && strings.HasPrefix(e.Files[0], "docs/evidence/") && strings.HasPrefix(e.Files[1], "docs/evidence/") {
			e.CleanupIssue = 0
			e.Reason = "Before/after measurement records preserve the original observations, including unchanged rows."
		}
		if old, ok := previous[e.Key]; ok {
			e.CleanupIssue, e.Reason = old.CleanupIssue, old.Reason
		}
		entries[e.Key] = e
	}
	value := catalog{Schema: 1, AdoptionRevision: adoptionRevision, Scanner: scannerVersion, SettingsSHA: sha, Entries: []entry{}}
	for _, e := range entries {
		value.Entries = append(value.Entries, e)
	}
	sort.Slice(value.Entries, func(i, j int) bool { return value.Entries[i].Key < value.Entries[j].Key })
	data, err := json.MarshalIndent(value, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(catalogPath, append(data, '\n'), 0o644)
}

// readCatalog requires fixed policy, unique identities and one ownership rationale.
func readCatalog(path string) (catalog, map[string]entry, error) {
	var value catalog
	if err := decode(path, &value, true); err != nil {
		return value, nil, fmt.Errorf("catalog: %w", err)
	}
	if value.Schema != 1 || value.AdoptionRevision != adoptionRevision || value.Scanner != scannerVersion || len(value.SettingsSHA) != 64 || value.Entries == nil {
		return value, nil, fmt.Errorf("invalid catalog policy")
	}
	entries := make(map[string]entry)
	for _, e := range value.Entries {
		key, _ := json.Marshal([]string{e.Format, e.Files[0], e.Files[1], e.FragmentSHA})
		if e.Key != digest(key) || e.Occurrences < 1 || e.Format == "" || e.Files[0] == "" || e.Files[0] > e.Files[1] || len(e.FragmentSHA) != 64 {
			return value, nil, fmt.Errorf("invalid catalog identity")
		}
		if _, exists := entries[e.Key]; exists {
			return value, nil, fmt.Errorf("duplicate catalog identity")
		}
		if (e.CleanupIssue == cleanupOwner) == (strings.TrimSpace(e.Reason) != "") || (e.CleanupIssue != 0 && e.CleanupIssue != cleanupOwner) {
			return value, nil, fmt.Errorf("entry %s needs one cleanup owner or deliberate-copy reason", e.Key)
		}
		entries[e.Key] = e
	}
	return value, entries, nil
}

// check rejects catalog growth, unaccepted copies, stale entries and unproven ownership.
func check(reportPath, catalogPath, basePath, configPath, ownerPath, revision, baseReportPath string) error {
	r, err := readReport(reportPath)
	if err != nil {
		return err
	}
	c, accepted, err := readCatalog(catalogPath)
	if err != nil {
		return err
	}
	sha, err := settings(configPath)
	if err != nil {
		return err
	}
	if c.SettingsSHA != sha {
		return fmt.Errorf("detection settings changed")
	}
	var previous map[string]entry
	if revision == adoptionRevision {
		data, err := json.Marshal(c)
		if err != nil || digest(append(data, '\n')) != adoptionCatalogSHA {
			return fmt.Errorf("catalog bootstrap requires the exact reviewed adoption catalog")
		}
	} else {
		if basePath == "" {
			return fmt.Errorf("catalog bootstrap requires exact adoption revision")
		}
		var base catalog
		base, previous, err = readCatalog(basePath)
		if err != nil {
			return err
		}
		if base.SettingsSHA != c.SettingsSHA {
			return fmt.Errorf("catalog settings policy changed")
		}
		for key, e := range accepted {
			old, ok := previous[key]
			if !ok || e.Occurrences > old.Occurrences {
				return fmt.Errorf("catalog growth: %s; share the code instead of adding accepted copies", key)
			}
		}
	}
	for _, e := range accepted {
		if e.CleanupIssue == cleanupOwner {
			var owner struct {
				Number int             `json:"number"`
				State  string          `json:"state"`
				PR     json.RawMessage `json:"pull_request"`
			}
			if err := decode(ownerPath, &owner, false); err != nil {
				return fmt.Errorf("open cleanup owner: %w", err)
			}
			if owner.Number != cleanupOwner || owner.State != "open" || len(owner.PR) != 0 {
				return fmt.Errorf("open cleanup owner #%d is not proven", cleanupOwner)
			}
			break
		}
	}
	var baseScan *report
	if basePath != "" && baseReportPath != "" {
		value, err := readReport(baseReportPath)
		if err != nil {
			return fmt.Errorf("base scan: %w", err)
		}
		baseScan = &value
	}
	observed := make(map[string]int)
	split := make(map[pair]bool)
	for _, copy := range *r.Duplicates {
		e := identity(copy)
		if modulePair(e) {
			if !moduleSharedAtBase(copy, revision) {
				return unaccepted(copy)
			}
			continue
		}
		observed[e.Key]++
		if observed[e.Key] > accepted[e.Key].Occurrences {
			ok, err := splitAtBase(copy, previous, baseScan, revision)
			if err != nil {
				return err
			}
			if !ok {
				return unaccepted(copy)
			}
			// Accepted by the base scan, not by this identity's catalog entry.
			observed[e.Key]--
			split[pair{e.Format, e.Files}] = true
		}
	}
	// Each piece of reference text may be shared no more often than the base
	// scan shared it: otherwise removed duplication would pay for a new copy. The
	// live side repeats the reference side's tokens, so this bounds both.
	for p := range split {
		frozen := p.Files[0]
		if !strings.HasPrefix(frozen, frozenReferencePrefix) {
			frozen = p.Files[1]
		}
		head, base := pairTotals(*r.Duplicates, p), pairTotals(*baseScan.Duplicates, p)
		cuts := cutsIn(*r.Duplicates, *baseScan.Duplicates, p, frozen)
		text, err := os.ReadFile(frozen)
		if err != nil || coverageGrows(sidesIn(*r.Duplicates, p, frozen), sidesIn(*baseScan.Duplicates, p, frozen), text, cuts) {
			return fmt.Errorf("frozen-reference split shares text of %s more often than the base scan did (pair %s and %s); share the code instead", frozen, p.Files[0], p.Files[1])
		}
		// The scanner reports both fragments of a cut sharing one token, on one
		// line, so each fragment beyond the base's clone count may add one line
		// and one token; more is duplication the cut did not need.
		if head[1] > base[1]+cuts || head[2] > base[2]+cuts {
			return fmt.Errorf("frozen-reference split grows duplication: %s and %s report %d duplicated lines and %d tokens in %d clones, %d and %d in %d at the base; share the code instead", p.Files[0], p.Files[1], head[1], head[2], head[0], base[1], base[2], base[0])
		}
	}
	for key, e := range accepted {
		if observed[key] != e.Occurrences {
			return fmt.Errorf("stale catalog entry: %s and %s; regenerate the catalog with the cleanup", e.Files[0], e.Files[1])
		}
	}
	fmt.Printf("DUPLICATION PASS: %d clones, %d duplicated lines; every identity and occurrence accepted, catalog only shrinks\n", len(*r.Duplicates), *r.Statistics.Total.DuplicatedLines)
	return nil
}

// unaccepted names both sides of a clone that nothing accepts.
func unaccepted(copy clone) error {
	return fmt.Errorf("unaccepted clone: %s:%d and %s:%d; share the code and regenerate the shrinking catalog", copy.First.Name, copy.First.Start, copy.Second.Name, copy.Second.Start)
}

// frozenPair reports whether either file of a clone pair is a frozen reference.
func frozenPair(files [2]string) bool {
	return strings.HasPrefix(files[0], frozenReferencePrefix) || strings.HasPrefix(files[1], frozenReferencePrefix)
}

// modulePair reports whether a clone joins two go.mod files.
func modulePair(e entry) bool {
	return e.Format == "go-module" && filepath.Base(e.Files[0]) == "go.mod" && filepath.Base(e.Files[1]) == "go.mod"
}

// moduleLines returns a go.mod file's lines without versions or trailing comments.
func moduleLines(data []byte) []string {
	lines := strings.Split(string(data), "\n")
	for i, line := range lines {
		line = strings.TrimSpace(line)
		if at := strings.Index(line, "//"); at > 0 {
			line = strings.TrimSpace(line[:at])
		}
		line = moduleVersion.ReplaceAllString(line, " VERSION")
		lines[i] = moduleToolchain.ReplaceAllString(line, "$1 VERSION")
	}
	return lines
}

// moduleSharedAtBase accepts a clone between two go.mod files only when both files
// already held every dependency line in it at the base revision, at any version and
// at least as often as now. A line that is new may also pass when Go added it as an
// indirect requirement to both, once each, inside a block that still holds a dependency
// both already shared: no module can leave that line out. The files are compared, not
// an earlier scan: a bump in one module splits a shared block, and the same bump in its
// sibling makes the block whole again without adding anything to it. A first or last line that differs is
// only partly inside the clone, so it is not a shared dependency. Anything that
// cannot be read is refused.
func moduleSharedAtBase(copy clone, revision string) bool {
	if !revisionPattern.MatchString(revision) {
		return false
	}
	sides := [2]location{copy.First, copy.Second}
	var blocks [2][]string
	var head, base [2]map[string]int
	var indirect [2]map[string]bool
	for i, side := range sides {
		current, err := os.ReadFile(side.Name)
		before, ok := atRevision(revision, side.Name)
		if err != nil || !ok {
			return false
		}
		lines := moduleLines(current)
		if side.Start < 1 || side.End < side.Start || side.End > len(lines) {
			return false
		}
		blocks[i] = lines[side.Start-1 : side.End]
		head[i], base[i] = make(map[string]int), make(map[string]int)
		indirect[i] = make(map[string]bool)
		for n, line := range strings.Split(string(current), "\n") {
			if moduleIndirect.MatchString(line) {
				indirect[i][lines[n]] = true
			}
		}
		for _, line := range lines {
			head[i][line]++
		}
		for _, line := range moduleLines(before) {
			base[i][line]++
		}
	}
	if len(blocks[0]) != len(blocks[1]) {
		return false
	}
	shared := 0
	for n, line := range blocks[0] {
		if line != blocks[1][n] {
			if n == 0 || n == len(blocks[0])-1 {
				continue
			}
			return false
		}
		if moduleSyntax.MatchString(line) {
			continue
		}
		if head[0][line] > base[0][line] || head[1][line] > base[1][line] {
			if head[0][line] == 1 && head[1][line] == 1 && indirect[0][line] && indirect[1][line] {
				continue
			}
			return false
		}
		shared++
	}
	return shared > 0
}

// splitAtBase accepts an uncatalogued clone between one live file and one
// frozen reference only as a split of duplication the pinned scanner already
// reported at the base revision: the base catalog did not list this exact
// identity (a catalogued clone keeps its entry, so deleting one fails), the
// reference is byte-identical to its base, and the clone's side in the
// reference lies inside one clone the base scan reported for the pair, to the
// line and column, and strictly smaller unless it is that same clone (an edit
// that only reformats the live copy keeps the span and must keep its entry).
// An unchanged reference tokenizes identically, so text copied from any part
// of it that was not duplicated at the base, even part of a boundary line,
// never qualifies. The base passed this gate, so each
// reported clone there was catalogued or was itself such a split: a split of a
// split is accepted, and regions only shrink. check then bounds how often
// each piece of the reference is shared, and the pair's duplicated lines and
// tokens, by the base scan. Every other clone,
// and any proof that cannot be completed, is not a split.
func splitAtBase(copy clone, previous map[string]entry, baseScan *report, revision string) (bool, error) {
	e := identity(copy)
	if baseScan == nil {
		return false, nil
	}
	first := strings.HasPrefix(e.Files[0], frozenReferencePrefix)
	second := strings.HasPrefix(e.Files[1], frozenReferencePrefix)
	if first == second {
		return false, nil
	}
	for _, name := range e.Files {
		if filepath.IsAbs(name) || filepath.ToSlash(filepath.Clean(name)) != name || strings.HasPrefix(name, "../") || strings.Contains(name, ":") {
			return false, nil
		}
	}
	if _, catalogued := previous[e.Key]; catalogued {
		return false, nil
	}
	frozen := e.Files[0]
	if second {
		frozen = e.Files[1]
	}
	span, _ := sideIn(copy, frozen)
	inside := false
	for _, old := range *baseScan.Duplicates {
		was := identity(old)
		if region, ok := sideIn(old, frozen); ok && was.Format == e.Format && was.Files == e.Files && region.StartLoc.before(span.StartLoc) && span.EndLoc.before(region.EndLoc) && (was.Key == e.Key || !same(region, span)) {
			inside = true
		}
	}
	if !inside {
		return false, nil
	}
	if !revisionPattern.MatchString(revision) {
		return false, fmt.Errorf("invalid base revision for the frozen-reference proof")
	}
	baseFrozen, ok := atRevision(revision, frozen)
	if !ok {
		return false, nil
	}
	current, err := os.ReadFile(frozen)
	return err == nil && bytes.Equal(current, baseFrozen), nil
}

// pairTotals counts one pair's clones and sums their duplicated lines and tokens.
func pairTotals(clones []clone, p pair) [3]int {
	var totals [3]int
	for _, copy := range clones {
		if e := identity(copy); e.Format == p.Format && e.Files == p.Files {
			totals = [3]int{totals[0] + 1, totals[1] + copy.Lines, totals[2] + copy.Tokens}
		}
	}
	return totals
}

// same reports whether two sides span exactly the same reference text.
func same(a, b location) bool {
	return a.StartLoc.before(b.StartLoc) && b.StartLoc.before(a.StartLoc) && a.EndLoc.before(b.EndLoc) && b.EndLoc.before(a.EndLoc)
}

// cutsIn counts the cuts a head scan made in one pair's base clones: each
// head clone belongs to the first base clone holding its reference side, and a
// base clone with n such children was cut n-1 times. A base clone still in the
// head unchanged was not cut at all. Removing an unrelated clone of the pair
// changes no count.
func cutsIn(head, base []clone, p pair, frozen string) int {
	// A base occurrence is kept when the head reports the same identity over the
	// same reference span; another occurrence of that identity may still be cut.
	kept := func(old clone) bool {
		region, ok := sideIn(old, frozen)
		for _, copy := range head {
			if side, found := sideIn(copy, frozen); ok && found && identity(copy).Key == identity(old).Key && same(side, region) {
				return true
			}
		}
		return false
	}
	children := make([]int, len(base))
	for _, copy := range head {
		if e := identity(copy); e.Format != p.Format || e.Files != p.Files {
			continue
		}
		span, _ := sideIn(copy, frozen)
		for i, old := range base {
			if was := identity(old); was.Format != p.Format || was.Files != p.Files {
				continue
			}
			if region, ok := sideIn(old, frozen); ok && region.StartLoc.before(span.StartLoc) && span.EndLoc.before(region.EndLoc) {
				children[i]++
				break
			}
		}
	}
	cuts := 0
	for i, n := range children {
		if !kept(base[i]) {
			cuts += max(0, n-1)
		}
	}
	return cuts
}

// sidesIn returns the reference side of every clone of one pair.
func sidesIn(clones []clone, p pair, frozen string) []location {
	var sides []location
	for _, copy := range clones {
		if e := identity(copy); e.Format == p.Format && e.Files == p.Files {
			side, _ := sideIn(copy, frozen)
			sides = append(sides, side)
		}
	}
	return sides
}

// coverageGrows reports whether the head sides cover any piece of the
// reference more often than the base sides do. Pieces run between consecutive
// clone ends, by line and column; a side without coordinates fails closed.
// The scanner reports both fragments of a cut sharing the token at the cut, so
// up to cuts excess pieces are excused when each lies inside one line and its
// reference text is a single cutToken.
// Anything wider, or reaching across a line break, is refused.
func coverageGrows(head, base []location, text []byte, cuts int) bool {
	var marks []point
	for _, side := range append(append([]location{}, head...), base...) {
		if !side.StartLoc.before(side.EndLoc) {
			return true
		}
		marks = append(marks, *side.StartLoc, *side.EndLoc)
	}
	sort.Slice(marks, func(i, j int) bool { return !marks[j].before(&marks[i]) })
	count := func(sides []location, from, to *point) int {
		n := 0
		for _, side := range sides {
			if side.StartLoc.before(from) && to.before(side.EndLoc) {
				n++
			}
		}
		return n
	}
	lines := strings.Split(string(text), "\n")
	excused := 0
	for i := 0; i+1 < len(marks); i++ {
		from, to := &marks[i], &marks[i+1]
		if to.before(from) || count(head, from, to) <= count(base, from, to) {
			continue
		}
		if *from.Line != *to.Line || *from.Line < 1 || *from.Line > len(lines) {
			return true
		}
		line := []rune(lines[*from.Line-1])
		if *from.Column < 0 || *to.Column > len(line) {
			return true
		}
		word := string(line[*from.Column:*to.Column])
		excused++
		if excused > cuts || !cutToken.MatchString(word) {
			return true
		}
	}
	return false
}

// sideIn returns the side of a clone that lies in the named file.
func sideIn(copy clone, name string) (location, bool) {
	switch {
	case copy.First.Name == name && copy.Second.Name != name:
		return copy.First, true
	case copy.Second.Name == name && copy.First.Name != name:
		return copy.Second, true
	}
	return location{}, false
}

// atRevision reads one tracked file's bytes at a commit; absence is not an error.
func atRevision(revision, name string) ([]byte, bool) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	data, err := exec.CommandContext(ctx, "git", "show", revision+":"+name).Output()
	if err != nil {
		return nil, false
	}
	return data, true
}

// scan requires a fresh pinned report consistent with the independently staged sources.
func scan(scanner, output, configPath string) error {
	scanner, err := filepath.Abs(scanner)
	if err != nil {
		return err
	}
	output, err = filepath.Abs(output)
	if err != nil {
		return err
	}
	configPath, err = filepath.Abs(configPath)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	version, err := exec.CommandContext(ctx, scanner, "--version").CombinedOutput()
	if err != nil || strings.TrimSpace(string(version)) != scannerVersion {
		return fmt.Errorf("expected scanner %s, got %q (%v)", scannerVersion, version, err)
	}
	reportPath := filepath.Join(output, "jscpd-report.json")
	if _, err := os.Stat(output); !os.IsNotExist(err) {
		return fmt.Errorf("scan requires a fresh report directory")
	}
	stage, expected, err := stageSources(ctx, configPath)
	if err != nil {
		return err
	}
	defer os.RemoveAll(stage)
	var result bytes.Buffer
	started := time.Now()
	cmd := exec.CommandContext(ctx, scanner, "--no-gitignore", "--no-colors", "--no-tips", "--reporters", "console,json", "--output", output, "--config", configPath, ".")
	cmd.Dir = stage
	cmd.Stdout = io.MultiWriter(os.Stdout, &result)
	cmd.Stderr = cmd.Stdout
	scanErr := cmd.Run()
	if ctx.Err() != nil {
		return fmt.Errorf("scanner deadline: %w", ctx.Err())
	}
	r, err := readReport(reportPath)
	if err != nil {
		return err
	}
	detected, _ := time.Parse(time.RFC3339Nano, r.Statistics.DetectionDate)
	if detected.Before(started.Add(-time.Second)) || detected.After(time.Now().Add(time.Second)) {
		return fmt.Errorf("report was not produced during this scan")
	}
	for format, count := range expected {
		actual, ok := r.Statistics.Formats[format]
		// Upstream's statistics omit files below its 50-token threshold,
		// even though the walker and tokenizer read them. The independent
		// manifest proves the readable input scope; do not equate selected
		// files with threshold-eligible files or hide that distinction.
		if ok && (actual.Sources == nil || *actual.Sources > count) {
			return fmt.Errorf("incomplete source coverage: %s expected %d", format, count)
		}
	}
	for format := range r.Statistics.Formats {
		if expected[format] == 0 {
			return fmt.Errorf("unexpected analyzed source format")
		}
	}
	for _, copy := range *r.Duplicates {
		for _, where := range []location{copy.First, copy.Second} {
			if _, err := os.Stat(filepath.Join(stage, where.Name)); err != nil {
				return fmt.Errorf("clone outside selected tracked sources")
			}
		}
		data, err := os.ReadFile(filepath.Join(stage, copy.First.Name))
		if err != nil || !bytes.Contains(data, []byte(copy.Fragment)) {
			return fmt.Errorf("clone fragment is not in its selected source")
		}
	}
	manifest, _ := json.MarshalIndent(expected, "", "  ")
	if err := os.WriteFile(filepath.Join(output, "selected-source-counts.json"), append(manifest, '\n'), 0o600); err != nil {
		return err
	}
	count := len(*r.Duplicates)
	log := result.String()
	if !strings.Contains(log, fmt.Sprintf("Found %d clones.\n", count)) || !strings.Contains(log, "JSON report saved to "+reportPath+"\n") {
		return fmt.Errorf("scanner completion and report count do not agree")
	}
	thresholdErrors := 0
	for _, line := range strings.Split(log, "\n") {
		if strings.HasPrefix(line, "ERROR:") {
			if !strings.HasPrefix(line, "ERROR: jscpd found too many duplicates (") || !strings.HasSuffix(line, "over threshold (0.0%)") {
				return fmt.Errorf("scanner failed: %s", line)
			}
			thresholdErrors++
		}
	}
	if scanErr != nil {
		exit, ok := scanErr.(*exec.ExitError)
		if !ok || exit.ExitCode() != 1 || count == 0 || thresholdErrors != 1 {
			return fmt.Errorf("scanner failed: %w", scanErr)
		}
	} else if count != 0 || thresholdErrors != 0 {
		return fmt.Errorf("scanner did not enforce the zero threshold")
	}
	return nil
}

// stageSources copies readable tracked language sources without ignore-file suppression.
func stageSources(ctx context.Context, configPath string) (stage string, counts map[string]int, err error) {
	var formats struct {
		Extensions map[string]string `json:"extensions"`
		Names      map[string]string `json:"names"`
	}
	if err = json.Unmarshal(formatData, &formats); err != nil {
		return "", nil, err
	}
	var config struct {
		Ignore []string `json:"ignore"`
	}
	if err = decode(configPath, &config, false); err != nil {
		return "", nil, err
	}
	var ignores []*regexp.Regexp
	for _, pattern := range config.Ignore {
		// The pinned defaults use only literals, '*' and '**/'. Reject new
		// glob syntax instead of disagreeing silently with upstream globset.
		if strings.ContainsAny(pattern, "?[]{}\\") {
			return "", nil, fmt.Errorf("unsupported detection glob")
		}
		quoted := regexp.QuoteMeta(pattern)
		quoted = strings.ReplaceAll(quoted, `\*\*/`, "(?:.*/)?")
		quoted = strings.ReplaceAll(quoted, `\*\*`, ".*")
		quoted = strings.ReplaceAll(quoted, `\*`, "[^/]*")
		ignores = append(ignores, regexp.MustCompile("^"+quoted+"$"))
	}
	tracked, err := exec.CommandContext(ctx, "git", "ls-files", "-z", "--cached").Output()
	if err != nil {
		return "", nil, fmt.Errorf("tracked source inventory: %w", err)
	}
	stage, err = os.MkdirTemp("", "war-duplication-source-")
	if err != nil {
		return "", nil, err
	}
	defer func() {
		if err != nil {
			os.RemoveAll(stage)
		}
	}()
	counts = make(map[string]int)
	for _, name := range strings.Split(string(tracked), "\x00") {
		if name == "" {
			continue
		}
		if filepath.IsAbs(name) || filepath.ToSlash(filepath.Clean(name)) != name || strings.HasPrefix(name, "../") {
			return stage, nil, fmt.Errorf("invalid tracked path")
		}
		ignored, directoryExcluded := false, false
		for i, pattern := range ignores {
			if pattern.MatchString(name) {
				ignored = true
				directoryExcluded = strings.HasSuffix(config.Ignore[i], "/**")
				break
			}
		}
		if ignored && !directoryExcluded {
			continue
		}
		base := filepath.Base(name)
		if base == ".ignore" || base == ".gitignore" {
			continue
		}
		info, statErr := os.Lstat(name)
		if statErr != nil || !info.Mode().IsRegular() || info.Mode().Perm()&0o444 == 0 {
			return stage, nil, fmt.Errorf("unreadable or non-regular tracked source: %s", name)
		}
		// Known binary assets are not language inputs. For other paths, read
		// before language detection so unreadability cannot erase shebangs.
		format := formats.Names[base]
		if ext := filepath.Ext(base); format == "" && ext != base {
			format = formats.Extensions[strings.TrimPrefix(ext, ".")]
		}
		if format == "" && info.Size() > 1048576 {
			file, openErr := os.Open(name)
			if openErr != nil {
				return stage, nil, fmt.Errorf("unreadable tracked source: %s", name)
			}
			prefix, prefixErr := io.ReadAll(io.LimitReader(file, 4096))
			closeErr := file.Close()
			if prefixErr != nil || closeErr != nil {
				return stage, nil, fmt.Errorf("unreadable tracked source: %s", name)
			}
			if bytes.HasPrefix(prefix, []byte("#!")) {
				return stage, nil, fmt.Errorf("oversize tracked source: %s", name)
			}
			continue
		}
		data, readErr := os.ReadFile(name)
		if readErr != nil {
			return stage, nil, fmt.Errorf("unreadable tracked source: %s", name)
		}
		if format == "" {
			first, _, _ := strings.Cut(string(data), "\n")
			if strings.HasPrefix(first, "#!") {
				for _, shell := range []struct{ needle, format string }{{"python", "python"}, {"node", "javascript"}, {"ruby", "ruby"}, {"bash", "bash"}, {"/sh", "bash"}, {"perl", "perl"}, {"php", "php"}} {
					if strings.Contains(first, shell.needle) {
						format = shell.format
						break
					}
				}
			}
		}
		if format == "" {
			continue
		}
		if directoryExcluded {
			return stage, nil, fmt.Errorf("tracked source in excluded directory: %s; keep source outside generated/cache directories", name)
		}
		if len(data) > 1048576 {
			return stage, nil, fmt.Errorf("oversize tracked source: %s", name)
		}
		if !utf8.Valid(data) {
			return stage, nil, fmt.Errorf("invalid UTF-8 tracked source: %s", name)
		}
		for _, directive := range []string{"jscpd:" + "ignore-start", "jscpd:" + "ignore-end"} {
			if bytes.Contains(data, []byte(directive)) {
				return stage, nil, fmt.Errorf("inline duplication suppression: %s", name)
			}
		}
		lines := bytes.Count(data, []byte("\n"))
		if len(data) > 0 && data[len(data)-1] != '\n' {
			lines++
		}
		if lines < 5 || len(data) < 50 {
			continue
		}
		destination := filepath.Join(stage, filepath.FromSlash(name))
		if err = os.MkdirAll(filepath.Dir(destination), 0o700); err != nil {
			return stage, nil, err
		}
		if err = os.WriteFile(destination, data, 0o600); err != nil {
			return stage, nil, err
		}
		counts[format]++
	}
	if len(counts) == 0 {
		return stage, nil, fmt.Errorf("empty tracked source inventory")
	}
	return stage, counts, nil
}
