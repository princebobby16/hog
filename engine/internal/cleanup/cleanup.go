// Package cleanup finds and deletes old temporary files.
package cleanup

import (
	"cmp"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync/atomic"
	"syscall"
	"time"
)

const minAge = 24 * time.Hour

// Found is the result of a scan. Its files are private, so the only things
// Delete can remove are ones that Scan picked.
type Found struct {
	Dir   string
	Size  int64
	files []file
}

// Count returns how many files were found.
func (f *Found) Count() int { return len(f.files) }

type file struct {
	path    string // relative to Found.Dir
	size    int64
	modTime time.Time
}

// Folder is the part of a scan inside one folder.
type Folder struct {
	Name  string `json:"name"` // empty for files that aren't in a folder
	Files int    `json:"files"`
	Size  int64  `json:"size"`
}

// Folders adds up the files by the first folder they are in, largest first.
func (f *Found) Folders() []Folder {
	byName := make(map[string]*Folder)
	for _, file := range f.files {
		name, _, inFolder := strings.Cut(file.path, string(filepath.Separator))
		if !inFolder {
			name = ""
		}
		folder, ok := byName[name]
		if !ok {
			folder = &Folder{Name: name}
			byName[name] = folder
		}
		folder.Files++
		folder.Size += file.size
	}

	folders := make([]Folder, 0, len(byName))
	for _, folder := range byName {
		folders = append(folders, *folder)
	}
	slices.SortFunc(folders, func(a, b Folder) int {
		return cmp.Or(cmp.Compare(b.Size, a.Size), cmp.Compare(a.Name, b.Name))
	})
	return folders
}

// Deleted says what Delete did.
type Deleted struct {
	Files   int   `json:"files"`
	Freed   int64 `json:"freed"`   // bytes, counting only files that were really deleted
	Skipped int   `json:"skipped"` // in use, changed since the scan, or not allowed
}

// TempDir returns the user's temp folder. If the usual settings are missing,
// Windows can answer with its own folder instead, so anything that isn't
// clearly a temp folder is refused.
func TempDir() (string, error) {
	dir := filepath.Clean(os.TempDir())
	switch strings.ToLower(filepath.Base(dir)) {
	case "temp", "tmp":
		return dir, nil
	}
	return "", fmt.Errorf("%s doesn't look like a temp folder", dir)
}

// Scan finds files in dir that are older than 24 hours. It doesn't follow
// links, and it skips folders it isn't allowed to read. seen counts the files
// checked so far.
func Scan(dir string, seen *atomic.Int64) (*Found, error) {
	if _, err := os.ReadDir(dir); err != nil {
		return nil, err
	}

	cutoff := time.Now().Add(-minAge)
	found := &Found{Dir: dir}
	err := filepath.WalkDir(dir, func(path string, entry fs.DirEntry, err error) error {
		// WalkDir reports links as links, so they aren't regular files and it
		// doesn't go into them.
		if err != nil || !entry.Type().IsRegular() {
			return nil
		}
		seen.Add(1)
		info, err := entry.Info()
		if err != nil || !olderThan(info, cutoff) {
			return nil
		}
		rel, err := filepath.Rel(dir, path)
		if err != nil {
			return nil
		}
		found.files = append(found.files, file{path: rel, size: info.Size(), modTime: info.ModTime()})
		found.Size += info.Size()
		return nil
	})
	return found, err
}

// olderThan needs both dates to be old. Installers unpack new files that keep
// an old modified date, and those may still be in use.
func olderThan(info fs.FileInfo, cutoff time.Time) bool {
	data, ok := info.Sys().(*syscall.Win32FileAttributeData)
	if !ok {
		return false
	}
	created := time.Unix(0, data.CreationTime.Nanoseconds())
	return info.ModTime().Before(cutoff) && created.Before(cutoff)
}

// Delete permanently deletes the files a scan found. Files that are in use or
// have changed since the scan are skipped.
func Delete(found *Found) (Deleted, error) {
	var result Deleted

	// A Root can't reach anything outside its folder, even if a folder inside it
	// was swapped for a link after the scan.
	root, err := os.OpenRoot(found.Dir)
	if err != nil {
		return result, err
	}
	defer root.Close()

	for _, f := range found.files {
		info, err := root.Lstat(f.path)
		if err != nil || !info.Mode().IsRegular() || info.Size() != f.size || !info.ModTime().Equal(f.modTime) {
			result.Skipped++
			continue
		}
		if err := root.Remove(f.path); err != nil {
			result.Skipped++
			continue
		}
		result.Files++
		result.Freed += f.size
	}
	return result, nil
}
