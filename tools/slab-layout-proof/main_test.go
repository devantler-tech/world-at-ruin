package main

import (
	"strings"
	"testing"
)

func TestSlabLayoutVerdict(t *testing.T) {
	const pass = "TEST PASS: slab layout — card and script agree at all points (llvmpipe (LLVM 20), vulkan)"
	gl := strings.ReplaceAll(pass, "vulkan", "opengl3")
	for _, tc := range []struct {
		name, output, driver string
		accept               bool
	}{
		{"Vulkan", pass, "vulkan", true},
		{"OpenGL", gl, "opengl3", true},
		{"fallback", "WARNING: switching to OpenGL 3\n" + gl, "vulkan", false},
		{"silent", "", "vulkan", false},
		{"different device", "TEST PASS: slab layout — agree (Apple M2 Pro, vulkan)", "vulkan", false},
		{"duplicate", pass + "\n" + pass, "vulkan", false},
		{"test failure", "TEST FAIL: slab layout — card and script disagree\n" + pass, "vulkan", false},
		{"shader error", "SHADER ERROR: broken\n" + pass, "vulkan", false},
		{"script error", "SCRIPT ERROR: broken\n" + pass, "vulkan", false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if _, err := checkVerdict(strings.NewReader(tc.output), tc.driver); (err == nil) != tc.accept {
				t.Fatalf("checkVerdict returned %v, want accept=%t", err, tc.accept)
			}
		})
	}
}
