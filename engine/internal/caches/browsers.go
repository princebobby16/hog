package caches

import (
	"context"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"

	"github.com/shirou/gopsutil/v4/process"
)

// browser says where a browser keeps copies of web pages. Only those folders are
// listed, never cookies, passwords, history or bookmarks.
type browser struct {
	id, name, exe string
	dir           string   // inside LOCALAPPDATA
	folders       []string // patterns inside dir
}

var chromium = []string{`*\Cache`, `*\Code Cache`, `*\GPUCache`, "ShaderCache", "GrShaderCache"}

var browsers = []browser{
	{"chrome", "Chrome", "chrome.exe", `Google\Chrome\User Data`, chromium},
	{"edge", "Edge", "msedge.exe", `Microsoft\Edge\User Data`, chromium},
	{"brave", "Brave", "brave.exe", `BraveSoftware\Brave-Browser\User Data`, chromium},
	{"firefox", "Firefox", "firefox.exe", `Mozilla\Firefox\Profiles`, []string{`*\cache2`}},
}

func browserCaches(local string) []cache {
	var list []cache
	for _, b := range browsers {
		dir := filepath.Join(local, b.dir)
		list = append(list, cache{
			Item: Item{ID: "browser-" + b.id, Name: b.name + " cache", Detail: "You stay signed in. Close " + b.name + " first"},
			size: func(ctx context.Context) (int64, error) {
				var total int64
				for _, folder := range cacheFolders(dir, b.folders) {
					size, err := dirSize(ctx, filepath.Join(dir, folder))
					if err != nil && !errors.Is(err, errNotFound) {
						return 0, err
					}
					total += size
				}
				return total, nil
			},
			blocked: func() string {
				if isProtected(dir, b.folders, canRead) {
					return "Protected, clear it in " + b.name + ": Ctrl+Shift+Delete"
				}
				return ""
			},
			clear: func(ctx context.Context) error {
				open, err := isOpen(ctx, b.exe)
				if err != nil {
					return err
				}
				if open {
					return fmt.Errorf("%s is still running, maybe in the background. End it in the Memory view first", b.name)
				}
				err = removeFolders(dir, b.folders)
				if errors.Is(err, fs.ErrPermission) {
					return fmt.Errorf("Windows or your antivirus protects these files. Clear them in %s: Ctrl+Shift+Delete", b.name)
				}
				return err
			},
		})
	}
	return list
}

func canRead(path string) error {
	file, err := os.Open(path)
	if err != nil {
		return err
	}
	return file.Close()
}

// isProtected reports whether other programs are kept out of any of the browser's
// cache folders. Security software does that to stop password theft, so hog
// respects it. It tries a few files, because a single one can be special.
func isProtected(dir string, patterns []string, read func(path string) error) bool {
	const enough = 3
	for _, folder := range cacheFolders(dir, patterns) {
		denied := 0
		filepath.WalkDir(filepath.Join(dir, folder), func(path string, entry fs.DirEntry, err error) error {
			if err != nil || !entry.Type().IsRegular() {
				return nil
			}
			if !errors.Is(read(path), fs.ErrPermission) {
				denied = 0
				return fs.SkipAll
			}
			if denied++; denied == enough {
				return fs.SkipAll
			}
			return nil
		})
		if denied == enough {
			return true
		}
	}
	return false
}

// cacheFolders returns the real folders in dir that match, relative to dir.
func cacheFolders(dir string, patterns []string) []string {
	var found []string
	for _, pattern := range patterns {
		matches, _ := filepath.Glob(filepath.Join(dir, pattern))
		for _, match := range matches {
			// Lstat, so a link to somewhere else doesn't count as a folder.
			if info, err := os.Lstat(match); err != nil || !info.IsDir() {
				continue
			}
			if folder, err := filepath.Rel(dir, match); err == nil {
				found = append(found, folder)
			}
		}
	}
	return found
}

func removeFolders(dir string, patterns []string) error {
	root, err := os.OpenRoot(dir) // nothing outside dir can be removed
	if err != nil {
		return err
	}
	defer root.Close()
	var errs []error
	for _, folder := range cacheFolders(dir, patterns) {
		errs = append(errs, root.RemoveAll(folder))
	}
	return errors.Join(errs...)
}

func isOpen(ctx context.Context, exe string) (bool, error) {
	running, err := process.ProcessesWithContext(ctx)
	if err != nil {
		return false, err
	}
	for _, p := range running {
		if name, err := p.NameWithContext(ctx); err == nil && strings.EqualFold(name, exe) {
			return true, nil
		}
	}
	return false, nil
}
