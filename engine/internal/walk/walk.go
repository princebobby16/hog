// Package walk goes through large folders quickly by reading several at once.
package walk

import (
	"context"
	"io/fs"
	"os"
	"path/filepath"
	"sync"
)

const workers = 16

// Files calls visit for every regular file under dir. It doesn't follow links,
// and it skips folders it isn't allowed to read. visit must be safe to call from
// several goroutines at once.
func Files(ctx context.Context, dir string, visit func(folder string, info fs.FileInfo)) error {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return err
	}

	var wg sync.WaitGroup
	busy := make(chan struct{}, workers)
	var each func(folder string, entries []fs.DirEntry)
	read := func(folder string) {
		if ctx.Err() != nil {
			return
		}
		entries, _ := os.ReadDir(folder) // whatever could be read
		each(folder, entries)
	}
	each = func(folder string, entries []fs.DirEntry) {
		for _, entry := range entries {
			switch {
			case entry.IsDir():
				path := filepath.Join(folder, entry.Name())
				select {
				case busy <- struct{}{}:
					wg.Go(func() {
						defer func() { <-busy }()
						read(path)
					})
				default: // everyone is busy, so do it here
					read(path)
				}
			case entry.Type().IsRegular():
				if info, err := entry.Info(); err == nil {
					visit(folder, info)
				}
			}
		}
	}
	each(dir, entries)
	wg.Wait()
	return ctx.Err()
}
