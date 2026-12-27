package walk

import (
	"context"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sync/atomic"
	"testing"
)

func TestFiles(t *testing.T) {
	dir := t.TempDir()
	const folders, files = 60, 5
	for i := range folders {
		sub := filepath.Join(dir, fmt.Sprint(i%7), fmt.Sprint(i), "deep")
		if err := os.MkdirAll(sub, 0o755); err != nil {
			t.Fatal(err)
		}
		for j := range files {
			if err := os.WriteFile(filepath.Join(sub, fmt.Sprint(j)), []byte("abc"), 0o644); err != nil {
				t.Fatal(err)
			}
		}
	}

	var count, size atomic.Int64
	visit := func(folder string, info fs.FileInfo) {
		if filepath.Base(folder) != "deep" {
			t.Errorf("wrong folder %s", folder)
		}
		count.Add(1)
		size.Add(info.Size())
	}
	if err := Files(t.Context(), dir, visit); err != nil {
		t.Fatal(err)
	}
	if count.Load() != folders*files || size.Load() != folders*files*3 {
		t.Errorf("got %d files, %d bytes", count.Load(), size.Load())
	}

	if err := Files(t.Context(), filepath.Join(dir, "gone"), visit); err == nil {
		t.Error("walked a missing folder")
	}
	stopped, stop := context.WithCancel(t.Context())
	stop()
	if err := Files(stopped, dir, visit); !errors.Is(err, context.Canceled) {
		t.Errorf("stopped: %v", err)
	}
}
