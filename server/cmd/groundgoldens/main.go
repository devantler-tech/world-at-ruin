// Command groundgoldens prints the deterministic cross-tier ground fixtures.
package main

import (
	"bytes"
	"flag"
	"log"
	"os"
	"path/filepath"

	"github.com/devantler-tech/world-at-ruin/server/internal/groundgoldens"
)

// main writes the reproducible corpus to standard output or reports generation failure.
func main() {
	layout := flag.String("ruins", "", "generate obstacle traces using this footprint file")
	flag.Parse()
	var raw []byte
	var err error
	if *layout == "" {
		raw, err = groundgoldens.Bytes()
	} else {
		data, readErr := os.ReadFile(filepath.Clean(*layout))
		if readErr != nil {
			log.Fatal(readErr)
		}
		raw, err = groundgoldens.RuinBytes(bytes.NewReader(data))
	}
	if err != nil {
		log.Fatal(err)
	}
	if _, err := os.Stdout.Write(raw); err != nil {
		log.Fatal(err)
	}
}
