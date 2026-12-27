package cleanup

import (
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"sync/atomic"
	"syscall"
	"testing"
	"time"
)

// Every test works inside t.TempDir(), never the real temp folder.

func write(t *testing.T, path string, size int, created, modified time.Duration) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	f, err := os.Create(path)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	if _, err := f.Write(make([]byte, size)); err != nil {
		t.Fatal(err)
	}
	c := syscall.NsecToFiletime(time.Now().Add(-created).UnixNano())
	m := syscall.NsecToFiletime(time.Now().Add(-modified).UnixNano())
	if err := syscall.SetFileTime(syscall.Handle(f.Fd()), &c, &m, &m); err != nil {
		t.Fatal(err)
	}
}

func exists(path string) bool {
	_, err := os.Lstat(path)
	return err == nil
}

func scan(t *testing.T, dir string, wantCount int, wantSize int64) *Found {
	t.Helper()
	found, err := Scan(dir, new(atomic.Int64))
	if err != nil {
		t.Fatal(err)
	}
	if found.Count() != wantCount || found.Size != wantSize {
		t.Fatalf("found %d files, %d bytes; want %d files, %d bytes: %+v", found.Count(), found.Size, wantCount, wantSize, found.files)
	}
	return found
}

const old, recent = 48 * time.Hour, time.Hour

func TestScanAndDeleteOnlyOldFiles(t *testing.T) {
	dir := t.TempDir()
	oldFile := filepath.Join(dir, "old.tmp")
	nested := filepath.Join(dir, "a", "b", "old.tmp")
	newFile := filepath.Join(dir, "new.tmp")
	unpacked := filepath.Join(dir, "unpacked.dll") // new, with an old modified date
	edited := filepath.Join(dir, "edited.log")     // old, but still being written
	write(t, oldFile, 100, old, old)
	write(t, nested, 50, old, old)
	write(t, newFile, 10, recent, recent)
	write(t, unpacked, 10, recent, old)
	write(t, edited, 10, old, recent)

	got, err := Delete(scan(t, dir, 2, 150))
	if err != nil {
		t.Fatal(err)
	}
	if want := (Deleted{Files: 2, Freed: 150}); got != want {
		t.Errorf("got %+v, want %+v", got, want)
	}
	if exists(oldFile) || exists(nested) {
		t.Error("an old file is still there")
	}
	if !exists(newFile) || !exists(unpacked) || !exists(edited) {
		t.Error("a file that should be kept was deleted")
	}
}

func TestDeleteSkipsLockedAndChangedFiles(t *testing.T) {
	dir := t.TempDir()
	locked := filepath.Join(dir, "locked.tmp")
	changed := filepath.Join(dir, "changed.tmp")
	write(t, locked, 100, old, old)
	write(t, changed, 100, old, old)
	write(t, filepath.Join(dir, "free.tmp"), 7, old, old)
	found := scan(t, dir, 3, 207)

	name, err := syscall.UTF16PtrFromString(locked)
	if err != nil {
		t.Fatal(err)
	}
	h, err := syscall.CreateFile(name, syscall.GENERIC_READ, syscall.FILE_SHARE_READ, nil, syscall.OPEN_EXISTING, 0, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer syscall.CloseHandle(h)
	if err := os.WriteFile(changed, []byte("new content"), 0o644); err != nil {
		t.Fatal(err)
	}

	got, err := Delete(found)
	if err != nil {
		t.Fatal(err)
	}
	if want := (Deleted{Files: 1, Freed: 7, Skipped: 2}); got != want {
		t.Errorf("got %+v, want %+v", got, want)
	}
	if !exists(locked) || !exists(changed) {
		t.Error("a skipped file was deleted")
	}
}

// junction links a folder. Unlike symlinks, it doesn't need administrator rights.
func junction(t *testing.T, link, target string) {
	t.Helper()
	if out, err := exec.Command("cmd", "/c", "mklink", "/J", link, target).CombinedOutput(); err != nil {
		t.Fatalf("mklink: %v: %s", err, out)
	}
}

func TestLinksAreNotFollowed(t *testing.T) {
	dir, outside := t.TempDir(), t.TempDir()
	precious := filepath.Join(outside, "precious.txt")
	write(t, precious, 100, old, old)

	// A link that is there during the scan.
	junction(t, filepath.Join(dir, "link"), outside)
	scan(t, dir, 0, 0)

	// A real folder that is swapped for a link after the scan.
	write(t, filepath.Join(dir, "sub", "precious.txt"), 100, old, old)
	found := scan(t, dir, 1, 100)
	info, err := os.Stat(precious)
	if err != nil {
		t.Fatal(err)
	}
	found.files[0].modTime = info.ModTime() // make the outside file match exactly
	if err := os.RemoveAll(filepath.Join(dir, "sub")); err != nil {
		t.Fatal(err)
	}
	junction(t, filepath.Join(dir, "sub"), outside)

	got, err := Delete(found)
	if err != nil {
		t.Fatal(err)
	}
	if got.Files != 0 || !exists(precious) {
		t.Errorf("a file outside the folder was deleted: %+v", got)
	}
}

func TestFolders(t *testing.T) {
	dir := t.TempDir()
	write(t, filepath.Join(dir, "loose.tmp"), 5, old, old)
	write(t, filepath.Join(dir, "small", "a.tmp"), 10, old, old)
	write(t, filepath.Join(dir, "big", "a.tmp"), 100, old, old)
	write(t, filepath.Join(dir, "big", "deep", "b.tmp"), 50, old, old)

	got := scan(t, dir, 4, 165).Folders()
	want := []Folder{{"big", 2, 150}, {"small", 1, 10}, {"", 1, 5}}
	if !slices.Equal(got, want) {
		t.Errorf("got %+v, want %+v", got, want)
	}
}

func TestTempDir(t *testing.T) {
	t.Setenv("TMP", `C:\Users\someone\AppData\Local\Temp`)
	if _, err := TempDir(); err != nil {
		t.Error(err)
	}
	t.Setenv("TMP", `C:\Windows`)
	if dir, err := TempDir(); err == nil {
		t.Errorf("accepted %s", dir)
	}
}
