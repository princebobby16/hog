// Package bigfiles finds the largest files in a folder. It only looks: nothing
// here changes or deletes anything.
package bigfiles

import (
	"cmp"
	"context"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"sync"
	"sync/atomic"
	"syscall"

	"hog/internal/walk"
)

// File is one large file.
type File struct {
	Name   string `json:"name"`
	Folder string `json:"folder"`
	Size   int64  `json:"size"`
}

// Attributes of files that are only online, such as OneDrive files that haven't
// been downloaded. They take no space here.
const onlineOnly = 0x1000 | 0x40000 | 0x400000 // OFFLINE, RECALL_ON_OPEN, RECALL_ON_DATA_ACCESS

// Find returns up to limit files of at least minSize, largest first. It doesn't
// follow links, and it skips folders it isn't allowed to read. seen counts the
// files checked so far.
func Find(ctx context.Context, dir string, minSize int64, limit int, seen *atomic.Int64) ([]File, error) {
	var mu sync.Mutex
	found := []File{}
	err := walk.Files(ctx, dir, func(folder string, info fs.FileInfo) {
		seen.Add(1)
		if info.Size() < minSize {
			return
		}
		if data, ok := info.Sys().(*syscall.Win32FileAttributeData); ok && data.FileAttributes&onlineOnly != 0 {
			return
		}
		mu.Lock()
		defer mu.Unlock()
		found = append(found, File{Name: info.Name(), Folder: folder, Size: info.Size()})
	})
	if err != nil {
		return nil, err
	}

	slices.SortFunc(found, func(a, b File) int {
		return cmp.Or(cmp.Compare(b.Size, a.Size), cmp.Compare(a.Name, b.Name))
	})
	return found[:min(limit, len(found))], nil
}

// Show opens the file's folder in File Explorer with the file selected. It
// doesn't open the file itself.
func Show(f File) error {
	path := filepath.Join(f.Folder, f.Name)
	if _, err := os.Lstat(path); err != nil {
		return fmt.Errorf("%s isn't there any more", f.Name)
	}
	cmd := exec.Command(filepath.Join(os.Getenv("SystemRoot"), "explorer.exe"))
	cmd.SysProcAttr = &syscall.SysProcAttr{CmdLine: showArgs(path)}
	if err := cmd.Start(); err != nil {
		return err
	}
	go cmd.Wait() // Explorer's exit code is 1 even when it worked
	return nil
}

// showArgs builds the command line by hand, because Explorer wants quotes around
// only the path. A Windows path can't contain quotes itself.
func showArgs(path string) string {
	return `explorer.exe /select,"` + path + `"`
}
