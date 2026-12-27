package caches

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
)

func TestShrinkDisk(t *testing.T) {
	path := filepath.Join(t.TempDir(), "disk.vhdx")
	var did []string
	busy := 2
	fresh := func() shrinkSteps {
		did, busy = nil, 2
		if err := os.WriteFile(path, make([]byte, 1000), 0o644); err != nil {
			t.Fatal(err)
		}
		return shrinkSteps{
			trim: func(context.Context) error { did = append(did, "trim"); return nil },
			stop: func(context.Context) error { did = append(did, "stop"); return nil },
			inUse: func(string) error {
				if busy--; busy >= 0 {
					return errors.New("in use")
				}
				did = append(did, "free")
				return nil
			},
			compact: func(_ context.Context, path string) error {
				did = append(did, "compact")
				return os.Truncate(path, 100)
			},
			pause: time.Millisecond,
		}
	}

	freed, err := shrinkDisk(t.Context(), path, fresh())
	if err != nil || freed != 900 {
		t.Errorf("freed %d, %v", freed, err)
	}
	if want := []string{"trim", "stop", "free", "compact"}; !slices.Equal(did, want) {
		t.Errorf("did %v, want %v", did, want)
	}

	// A failed step stops everything after it.
	steps := fresh()
	steps.trim = func(context.Context) error { return errors.New("no") }
	if _, err := shrinkDisk(t.Context(), path, steps); err == nil || len(did) != 0 {
		t.Errorf("trim failed: did %v, %v", did, err)
	}
	steps = fresh()
	steps.stop = func(context.Context) error { return errors.New("no") }
	if _, err := shrinkDisk(t.Context(), path, steps); err == nil || slices.Contains(did, "compact") {
		t.Errorf("stop failed: did %v, %v", did, err)
	}
}

func TestOpenAlone(t *testing.T) {
	path := filepath.Join(t.TempDir(), "disk.vhdx")
	file, err := os.Create(path)
	if err != nil {
		t.Fatal(err)
	}
	if openAlone(path) == nil {
		t.Error("opened a file that is in use")
	}
	file.Close()
	if err := openAlone(path); err != nil {
		t.Errorf("free file: %v", err)
	}
}

func TestCompactCommand(t *testing.T) {
	script, err := compactScript(`C:\Users\a b\docker_data.vhdx`)
	if want := "select vdisk file=\"C:\\Users\\a b\\docker_data.vhdx\"\r\ncompact vdisk\r\n"; err != nil || script != want {
		t.Errorf("got %q, %v", script, err)
	}
	for _, path := range []string{"C:\\a\"\r\nclean", "C:\\é.vhdx"} {
		if _, err := compactScript(path); err == nil {
			t.Errorf("accepted %q", path)
		}
	}
	if got := elevate(`C:\d.exe`, `C:\it's\x.txt`); !strings.Contains(got, `'/s "C:\it''s\x.txt"'`) {
		t.Errorf("got %s", got)
	}
	if compactResult("0\r\n") != nil || compactResult(declined) == nil || compactResult("-2147212244") == nil {
		t.Error("misread diskpart's answer")
	}
}
