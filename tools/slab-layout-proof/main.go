package main

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

func main() {
	if err := prove(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

// prove exercises both Linux software renderers. Each run must use the requested
// driver and provide its own exact verdict.
func prove() error {
	drivers, err := filepath.Glob("/usr/share/vulkan/icd.d/lvp_icd*.json")
	if err != nil || len(drivers) != 1 {
		return fmt.Errorf("expected one lavapipe driver, found %d", len(drivers))
	}
	scratch, err := os.MkdirTemp("", "slab-layout-proof-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(scratch)

	env := append(os.Environ(),
		"VK_DRIVER_FILES="+drivers[0], "VK_ICD_FILENAMES="+drivers[0],
		"LIBGL_ALWAYS_SOFTWARE=1", "WAR_ZONE_URL=", "WAR_UPDATE_CHECK=0",
		"WAR_SAVE_PATH="+filepath.Join(scratch, "save.json"),
		"WAR_VAULT_PATH="+filepath.Join(scratch, "vault.json"),
	)
	for _, target := range []struct{ method, driver string }{
		{"forward_plus", "vulkan"},
		{"gl_compatibility", "opengl3"},
	} {
		message, err := runRenderer(scratch, target.method, target.driver, env)
		if err != nil {
			return fmt.Errorf("%s (%s): %w", target.method, target.driver, err)
		}
		fmt.Println(message)
	}
	return nil
}

func runRenderer(scratch, method, driver string, env []string) (string, error) {
	log, err := os.OpenFile(filepath.Join(scratch, driver+".log"), os.O_CREATE|os.O_EXCL|os.O_RDWR, 0600)
	if err != nil {
		return "", err
	}
	defer log.Close()

	cmd := exec.Command("timeout", "180", "xvfb-run", "--auto-servernum",
		"--server-args=-screen 0 640x480x24",
		"godot", "--rendering-method", method, "--rendering-driver", driver,
		"--audio-driver", "Dummy", "--path", "client", "res://tools/slab_layout_probe.tscn")
	cmd.Env, cmd.Stdout, cmd.Stderr = env, log, log
	runErr := cmd.Run()

	if _, err := log.Seek(0, io.SeekStart); err != nil {
		return "", err
	}
	message, verdictErr := checkVerdict(log, driver)
	return message, errors.Join(runErr, verdictErr)
}

func checkVerdict(output io.Reader, driver string) (string, error) {
	var verdict string
	scanner := bufio.NewScanner(output)
	for scanner.Scan() {
		line := scanner.Text()
		if strings.Contains(line, "TEST FAIL") || strings.Contains(line, "SHADER ERROR") ||
			strings.Contains(line, "SCRIPT ERROR") {
			return "", fmt.Errorf("slab layout probe failed: %s", line)
		}
		if !strings.HasPrefix(line, "TEST PASS: slab layout ") {
			continue
		}
		if verdict != "" || !strings.Contains(line, "(llvmpipe") || !strings.HasSuffix(line, ", "+driver+")") {
			return "", fmt.Errorf("expected one %s verdict from llvmpipe, got %q", driver, line)
		}
		verdict = line
	}
	if err := scanner.Err(); err != nil {
		return "", err
	}
	if verdict == "" {
		return "", errors.New("slab layout probe produced no verdict")
	}
	return verdict, nil
}
