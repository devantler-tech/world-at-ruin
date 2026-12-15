//go:build ignore

// Generate the independent file-format inventory from the pinned upstream
// Rust tables. The data is MIT-licensed; only names and extensions are retained.
package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"regexp"
)

// main extracts the pinned format table with upstream's last-entry-wins precedence.
func main() {
	if len(os.Args) != 3 {
		panic("usage: extract-formats RUST-TABLE OUTPUT")
	}
	data, err := os.ReadFile(os.Args[1])
	if err != nil {
		panic(err)
	}
	entries := regexp.MustCompile(`name:\s*"([^"]+)",\s*extensions:\s*&\[([^\]]*)\]`).FindAllSubmatch(data, -1)
	if len(entries) != 224 {
		panic(fmt.Sprintf("unexpected upstream format count: %d", len(entries)))
	}
	result := struct {
		Extensions map[string]string `json:"extensions"`
		Names      map[string]string `json:"names"`
	}{make(map[string]string), make(map[string]string)}
	quoted := regexp.MustCompile(`"([^"]+)"`)
	for _, entry := range entries {
		for _, ext := range quoted.FindAllSubmatch(entry[2], -1) {
			result.Extensions[string(ext[1])] = string(entry[1])
		}
	}
	_, names, found := bytes.Cut(data, []byte(`pub static FILE_NAMES: &[(&str, &str)] = &[`))
	if !found {
		panic("upstream file name table not found")
	}
	names, _, found = bytes.Cut(names, []byte("];"))
	if !found {
		panic("upstream file name table is incomplete")
	}
	pairs := regexp.MustCompile(`\("([^"]+)",\s*"([^"]+)"\)`).FindAllSubmatch(names, -1)
	if len(pairs) != 45 {
		panic(fmt.Sprintf("unexpected upstream file name count: %d", len(pairs)))
	}
	for _, entry := range pairs {
		result.Names[string(entry[1])] = string(entry[2])
	}
	output, err := json.MarshalIndent(result, "", "  ")
	if err != nil {
		panic(err)
	}
	if err := os.WriteFile(os.Args[2], append(output, '\n'), 0o644); err != nil {
		panic(err)
	}
}
