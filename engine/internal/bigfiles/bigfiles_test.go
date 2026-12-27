package bigfiles

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"sync/atomic"
	"testing"
)

func write(t *testing.T, path string, size int) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, make([]byte, size), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestFind(t *testing.T) {
	dir, outside := t.TempDir(), t.TempDir()
	write(t, filepath.Join(dir, "medium.bin"), 200)
	write(t, filepath.Join(dir, "a", "b", "large.bin"), 300)
	write(t, filepath.Join(dir, "edge.bin"), 100)
	write(t, filepath.Join(dir, "small.bin"), 99)
	write(t, filepath.Join(outside, "elsewhere.bin"), 900)
	link := filepath.Join(dir, "link")
	if out, err := exec.Command("cmd", "/c", "mklink", "/J", link, outside).CombinedOutput(); err != nil {
		t.Fatalf("mklink: %v: %s", err, out)
	}

	var seen atomic.Int64
	got, err := Find(context.Background(), dir, 100, 10, &seen)
	if err != nil {
		t.Fatal(err)
	}
	want := []File{
		{Name: "large.bin", Folder: filepath.Join(dir, "a", "b"), Size: 300},
		{Name: "medium.bin", Folder: dir, Size: 200},
		{Name: "edge.bin", Folder: dir, Size: 100},
	}
	if !slices.Equal(got, want) {
		t.Errorf("got %+v, want %+v", got, want)
	}
	if seen.Load() != 4 {
		t.Errorf("checked %d files, want 4", seen.Load())
	}

	if got, _ := Find(context.Background(), dir, 100, 1, &seen); !slices.Equal(got, want[:1]) {
		t.Errorf("limit: got %+v", got)
	}

	stopped, stop := context.WithCancel(context.Background())
	stop()
	if _, err := Find(stopped, dir, 100, 10, &seen); !errors.Is(err, context.Canceled) {
		t.Errorf("stopped: got %v", err)
	}
}

func TestShow(t *testing.T) {
	if err := Show(File{Name: "gone.bin", Folder: t.TempDir()}); err == nil {
		t.Error("showed a missing file")
	}
	if got, want := showArgs(`C:\My files, 1\a b.zip`), `explorer.exe /select,"C:\My files, 1\a b.zip"`; got != want {
		t.Errorf("got %s, want %s", got, want)
	}
}
