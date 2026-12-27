package caches

import (
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func TestRemoveFoldersKeepsEverythingElse(t *testing.T) {
	dir, outside := t.TempDir(), t.TempDir()
	write := func(path string) string {
		t.Helper()
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte("x"), 0o644); err != nil {
			t.Fatal(err)
		}
		return path
	}
	link := func(from, to string) {
		t.Helper()
		if out, err := exec.Command("cmd", "/c", "mklink", "/J", from, to).CombinedOutput(); err != nil {
			t.Fatalf("mklink: %v: %s", err, out)
		}
	}
	gone := []string{
		write(filepath.Join(dir, "Default", "Cache", "Cache_Data", "f_1")),
		write(filepath.Join(dir, "Profile 1", "Code Cache", "js", "a")),
		write(filepath.Join(dir, "ShaderCache", "b")),
	}
	kept := []string{
		write(filepath.Join(dir, "Default", "Login Data")),
		write(filepath.Join(dir, "Default", "Network", "Cookies")),
		write(filepath.Join(dir, "Default", "History")),
		write(filepath.Join(dir, "Local State")),
		write(filepath.Join(outside, "important.txt")),
	}
	link(filepath.Join(dir, "Default", "Cache", "link"), outside) // inside a cache
	link(filepath.Join(dir, "Default", "GPUCache"), outside)      // instead of a cache

	if err := removeFolders(dir, chromium); err != nil {
		t.Fatal(err)
	}
	for _, path := range gone {
		if _, err := os.Lstat(path); err == nil {
			t.Errorf("kept %s", path)
		}
	}
	for _, path := range kept {
		if _, err := os.Lstat(path); err != nil {
			t.Errorf("removed %s", path)
		}
	}
}

func TestIsOpen(t *testing.T) {
	self, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	if open, err := isOpen(t.Context(), filepath.Base(self)); err != nil || !open {
		t.Errorf("this test: got %v, %v", open, err)
	}
	if open, err := isOpen(t.Context(), "no-such-browser.exe"); err != nil || open {
		t.Errorf("missing: got %v, %v", open, err)
	}
}

func TestIsProtected(t *testing.T) {
	dir := t.TempDir()
	cache := filepath.Join(dir, "Default", "Cache")
	if err := os.MkdirAll(cache, 0o755); err != nil {
		t.Fatal(err)
	}
	denied := func(path string) error { return &fs.PathError{Op: "open", Path: path, Err: fs.ErrPermission} }
	if isProtected(dir, chromium, denied) {
		t.Error("an empty cache isn't protected")
	}
	for _, name := range []string{"a", "b", "c"} {
		if err := os.WriteFile(filepath.Join(cache, name), nil, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	if !isProtected(dir, chromium, denied) {
		t.Error("missed the protection")
	}
	if isProtected(dir, chromium, canRead) {
		t.Error("called readable files protected")
	}
	// Edge: a readable folder next to a protected one.
	readable := filepath.Join(dir, "ShaderCache", "x")
	os.MkdirAll(filepath.Dir(readable), 0o755)
	os.WriteFile(readable, nil, 0o644)
	mixed := func(path string) error {
		if path == readable {
			return nil
		}
		return denied(path)
	}
	if !isProtected(dir, chromium, mixed) {
		t.Error("missed a protected folder next to a readable one")
	}
	one := func(path string) error {
		if filepath.Base(path) == "a" {
			return denied(path)
		}
		return nil
	}
	if isProtected(dir, chromium, one) {
		t.Error("one denied file isn't protection")
	}
}
