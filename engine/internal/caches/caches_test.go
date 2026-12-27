package caches

import (
	"context"
	"errors"
	"maps"
	"os"
	"path/filepath"
	"testing"
)

func TestMeasureAndClear(t *testing.T) {
	size := int64(500)
	list := []cache{
		{
			Item:  Item{ID: "full", Name: "Full"},
			size:  func(context.Context) (int64, error) { return size, nil },
			clear: func(context.Context) error { size = 20; return nil },
		},
		{Item: Item{ID: "empty"}, size: func(context.Context) (int64, error) { return 0, nil }},
		{Item: Item{ID: "docker-logs"}, size: func(context.Context) (int64, error) { return 0, nil }},
		{Item: Item{ID: "missing"}, size: func(context.Context) (int64, error) { return 0, errNotFound }},
	}
	items := measure(t.Context(), list)
	if len(items) != 2 || items[1].ID != "docker-logs" || items[1].Clearable || items[0] != (Item{ID: "full", Name: "Full", Size: 500, Clearable: true}) {
		t.Errorf("got %+v", items)
	}
	if freed, err := clearFrom(t.Context(), func() []cache { return list }, "full"); err != nil || freed != 480 {
		t.Errorf("freed %d, %v", freed, err)
	}
	if _, err := clearFrom(t.Context(), func() []cache { return list }, "docker-disk"); err == nil {
		t.Error("cleared something that isn't in the list")
	}
}

func TestDumps(t *testing.T) {
	dir := t.TempDir()
	for name, size := range map[string]int{"a.dmp": 10, "b.DMP": 5, "notes.txt": 100} {
		if err := os.WriteFile(filepath.Join(dir, name), make([]byte, size), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.MkdirAll(filepath.Join(dir, "folder.dmp"), 0o755); err != nil {
		t.Fatal(err)
	}
	size, err := eachDump(dir, func(root *os.Root, name string) error { return root.Remove(name) })
	if err != nil || size != 15 {
		t.Errorf("got %d, %v", size, err)
	}
	left, _ := os.ReadDir(dir)
	if len(left) != 2 {
		t.Errorf("left %v, want the text file and the folder", left)
	}
	if _, err := eachDump(filepath.Join(dir, "gone"), nil); !errors.Is(err, errNotFound) {
		t.Errorf("missing folder: %v", err)
	}
}

func TestDirSize(t *testing.T) {
	dir := t.TempDir()
	os.MkdirAll(filepath.Join(dir, "a"), 0o755)
	os.WriteFile(filepath.Join(dir, "a", "x"), make([]byte, 7), 0o644)
	os.WriteFile(filepath.Join(dir, "y"), make([]byte, 3), 0o644)
	if size, err := dirSize(t.Context(), dir); err != nil || size != 10 {
		t.Errorf("got %d, %v", size, err)
	}
	if _, err := dirSize(t.Context(), "off"); !errors.Is(err, errNotFound) {
		t.Errorf("GOCACHE=off: %v", err)
	}
}

func TestParseSize(t *testing.T) {
	for in, want := range map[string]int64{"0B": 0, "512B": 512, "1.5kB": 1500, "20.5MB": 20_500_000, "1.25GB": 1_250_000_000} {
		if got, err := parseSize(in); err != nil || got != want {
			t.Errorf("%s: got %d, %v", in, got, err)
		}
	}
	if _, err := parseSize("lots"); err == nil {
		t.Error("read a size from nonsense")
	}
}

func TestParseUsage(t *testing.T) {
	got, err := parseUsage("Images\t5\t2\t4.2GB\t1.2GB (28%)\nContainers\t1\t1\t63B\t0B (0%)\nLocal Volumes\t3\t0\t2GB\t2GB (100%)\nBuild Cache\t9\t0\t500MB\t500MB\n")
	if err != nil {
		t.Fatal(err)
	}
	want := map[string]usage{
		"Images":        {4_200_000_000, 1_200_000_000, 5, 2},
		"Containers":    {63, 0, 1, 1},
		"Local Volumes": {2_000_000_000, 2_000_000_000, 3, 0},
		"Build Cache":   {500_000_000, 500_000_000, 9, 0},
	}
	if !maps.Equal(got, want) {
		t.Errorf("got %v", got)
	}
	if _, err := parseUsage("something else"); err == nil {
		t.Error("read a report from nonsense")
	}
}

func TestIDsAreUnique(t *testing.T) {
	seen := map[string]bool{"docker-disk": true}
	for _, c := range all() {
		if seen[c.ID] || c.clear == nil || c.size == nil {
			t.Errorf("bad item %q", c.ID)
		}
		seen[c.ID] = true
	}
}

func TestDockerCounts(t *testing.T) {
	for got, want := range map[string]string{
		imagesDetail(usage{}):                        "0 images",
		imagesDetail(usage{count: 1}):                "1 image, 0 used by a container",
		imagesDetail(usage{count: 5, active: 2}):     "5 images, 2 used by a container",
		containersDetail(usage{}):                    "0 containers",
		containersDetail(usage{count: 3, active: 1}): "3 containers, 1 running",
	} {
		if got != want {
			t.Errorf("got %q, want %q", got, want)
		}
	}
}
